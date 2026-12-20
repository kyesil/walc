/*
 * walc_epanet.c - Walculator shim on top of the OWA-EPANET 2.3 toolkit.
 *
 * walc_epanet_run() takes the text of an EPANET .inp file, runs the complete
 * hydraulic (and optionally water quality) simulation period by period with the
 * EN_* project API and returns every reporting-period result as one JSON string.
 * The JSON contract is documented in engine/README.md.
 *
 * The shim also reads three internal project fields that the public toolkit API
 * does not expose (temp file names, pump energy statistics, system flow balance);
 * it is always compiled together with the vendored EPANET 2.3.5 sources, so the
 * internal struct layout is known.
 *
 * Licence: MIT (same as EPANET). Copyright (c) Walculator authors.
 */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <time.h>

#include "epanet2_2.h"
#include "types.h"   /* internal Project struct (EPANET 2.3.5) */

#include "walc_epanet.h"

/* ------------------------------------------------------------------------ */
/* Limits                                                                    */
/* ------------------------------------------------------------------------ */

/** Max. number of stored result values (all fields, all elements, all periods). */
#define WALC_MAX_VALUES   4000000.0
/** Max. bytes of report text copied into the JSON. */
#define WALC_MAX_REPORT   65536
/** Max. number of distinct warnings recorded. */
#define WALC_MAX_WARNINGS 200
/** Max. number of error lines recorded. */
#define WALC_MAX_ERRORS   100

#define WARN_DECIMATED 900
#define WARN_REPORT_TRUNCATED 901

/* ------------------------------------------------------------------------ */
/* Growable string buffer                                                     */
/* ------------------------------------------------------------------------ */

typedef struct {
    char  *p;
    size_t len;
    size_t cap;
    int    oom;
} SBuf;

static int sb_reserve(SBuf *b, size_t extra)
{
    size_t need, ncap;
    char *np;
    if (b->oom) return 0;
    need = b->len + extra + 1;
    if (need <= b->cap) return 1;
    ncap = b->cap ? b->cap : 4096;
    while (ncap < need) ncap *= 2;
    np = (char *)realloc(b->p, ncap);
    if (np == NULL) { b->oom = 1; return 0; }
    b->p = np;
    b->cap = ncap;
    return 1;
}

static void sb_putn(SBuf *b, const char *s, size_t n)
{
    if (!sb_reserve(b, n)) return;
    memcpy(b->p + b->len, s, n);
    b->len += n;
    b->p[b->len] = '\0';
}

static void sb_puts(SBuf *b, const char *s) { sb_putn(b, s, strlen(s)); }

static void sb_printf(SBuf *b, const char *fmt, ...)
{
    char tmp[512];
    int n;
    va_list ap;
    va_start(ap, fmt);
    n = vsnprintf(tmp, sizeof(tmp), fmt, ap);
    va_end(ap);
    if (n < 0) return;
    if ((size_t)n >= sizeof(tmp)) n = (int)sizeof(tmp) - 1;
    sb_putn(b, tmp, (size_t)n);
}

/** Appends a JSON number; non-finite values become null. */
static void sb_num(SBuf *b, double v)
{
    char tmp[40];
    int n;
    if (!isfinite(v)) { sb_puts(b, "null"); return; }
    if (v == 0.0) { sb_putn(b, "0", 1); return; }
    n = snprintf(tmp, sizeof(tmp), "%.9g", v);
    if (n > 0) sb_putn(b, tmp, (size_t)n);
}

/** Appends a JSON string literal (with quotes), escaping as required. */
static void sb_str(SBuf *b, const char *s)
{
    const unsigned char *c;
    sb_putn(b, "\"", 1);
    if (s != NULL) for (c = (const unsigned char *)s; *c; c++)
    {
        switch (*c)
        {
        case '"':  sb_putn(b, "\\\"", 2); break;
        case '\\': sb_putn(b, "\\\\", 2); break;
        case '\n': sb_putn(b, "\\n", 2); break;
        case '\r': sb_putn(b, "\\r", 2); break;
        case '\t': sb_putn(b, "\\t", 2); break;
        default:
            if (*c < 0x20) sb_printf(b, "\\u%04x", (unsigned)*c);
            else sb_putn(b, (const char *)c, 1);
        }
    }
    sb_putn(b, "\"", 1);
}

/* ------------------------------------------------------------------------ */
/* Messages                                                                   */
/* ------------------------------------------------------------------------ */

typedef struct {
    int  code;
    long t;
    char msg[EN_MAXMSG + 1];
} Msg;

typedef struct {
    Msg errors[WALC_MAX_ERRORS];
    int nerrors;
    Msg warnings[WALC_MAX_WARNINGS];
    int nwarnings;
    int fatal;          /* first fatal error code (0 if none) */
} Msgs;

static void add_error(Msgs *m, int code, const char *text)
{
    Msg *e;
    int i;
    if (m->fatal == 0) m->fatal = code;
    for (i = 0; i < m->nerrors; i++)
        if (m->errors[i].code == code && strcmp(m->errors[i].msg, text ? text : "") == 0) return;
    if (m->nerrors >= WALC_MAX_ERRORS) return;
    e = &m->errors[m->nerrors++];
    e->code = code;
    e->t = -1;
    strncpy(e->msg, text ? text : "", EN_MAXMSG);
    e->msg[EN_MAXMSG] = '\0';
}

static void add_error_code(Msgs *m, int code)
{
    char text[EN_MAXMSG + 1] = "";
    EN_geterror(code, text, EN_MAXMSG);
    add_error(m, code, text);
}

static void add_warning(Msgs *m, int code, long t, const char *text)
{
    Msg *w;
    int i;
    char buf[EN_MAXMSG + 1] = "";
    for (i = 0; i < m->nwarnings; i++)
        if (m->warnings[i].code == code && m->warnings[i].t == t) return;
    if (m->nwarnings >= WALC_MAX_WARNINGS) return;
    if (text == NULL) { EN_geterror(code, buf, EN_MAXMSG); text = buf; }
    w = &m->warnings[m->nwarnings++];
    w->code = code;
    w->t = t;
    strncpy(w->msg, text, EN_MAXMSG);
    w->msg[EN_MAXMSG] = '\0';
}

/* ------------------------------------------------------------------------ */
/* Result storage                                                             */
/* ------------------------------------------------------------------------ */

enum { NF_HEAD, NF_PRESSURE, NF_DEMAND, NF_DEFICIT, NF_TANKLEVEL, NF_TANKVOLUME,
       NF_EMITTER, NF_LEAKAGE, NF_QUALITY, NF_COUNT };
static const char *NODE_FIELD_NAMES[NF_COUNT] = {
    "head", "pressure", "demand", "deficit", "tankLevel", "tankVolume",
    "emitterFlow", "leakageFlow", "quality" };

enum { LF_FLOW, LF_VELOCITY, LF_HEADLOSS, LF_UNITHEADLOSS, LF_STATUS, LF_SETTING,
       LF_FRICTION, LF_ENERGY, LF_PUMPEFFIC, LF_PUMPSTATE, LF_QUALITY, LF_COUNT };
static const char *LINK_FIELD_NAMES[LF_COUNT] = {
    "flow", "velocity", "headloss", "unitHeadloss", "status", "setting",
    "frictionFactor", "energy", "pumpEfficiency", "pumpState", "quality" };

typedef struct {
    int     nnodes, nlinks;
    int     nper;          /* stored periods (capacity) */
    int     stored;        /* periods actually stored */
    long   *times;
    double *node[NF_COUNT];  /* [period * nnodes + (i-1)] */
    double *link[LF_COUNT];  /* [period * nlinks + (i-1)] */
    int    *ntype, *ltype, *hasEmitter;
    int     hasLeakage;
} Results;

static void results_free(Results *r)
{
    int f;
    free(r->times);
    for (f = 0; f < NF_COUNT; f++) free(r->node[f]);
    for (f = 0; f < LF_COUNT; f++) free(r->link[f]);
    free(r->ntype);
    free(r->ltype);
    free(r->hasEmitter);
    memset(r, 0, sizeof(*r));
}

static int results_alloc(Results *r, int nnodes, int nlinks, int nper)
{
    int f;
    size_t nn = (size_t)(nnodes > 0 ? nnodes : 1);
    size_t nl = (size_t)(nlinks > 0 ? nlinks : 1);
    size_t np = (size_t)(nper > 0 ? nper : 1);
    r->nnodes = nnodes;
    r->nlinks = nlinks;
    r->nper = nper;
    r->stored = 0;
    r->times = (long *)calloc(np, sizeof(long));
    if (!r->times) return 0;
    for (f = 0; f < NF_COUNT; f++)
        if (!(r->node[f] = (double *)calloc(nn * np, sizeof(double)))) return 0;
    for (f = 0; f < LF_COUNT; f++)
        if (!(r->link[f] = (double *)calloc(nl * np, sizeof(double)))) return 0;
    r->ntype = (int *)calloc(nn + 1, sizeof(int));
    r->ltype = (int *)calloc(nl + 1, sizeof(int));
    r->hasEmitter = (int *)calloc(nn + 1, sizeof(int));
    return r->ntype && r->ltype && r->hasEmitter;
}

static double nodeval(EN_Project ph, int i, int prop)
{
    double v = 0.0;
    if (EN_getnodevalue(ph, i, prop, &v) != 0) v = 0.0;
    return v;
}

static double linkval(EN_Project ph, int i, int prop)
{
    double v = 0.0;
    if (EN_getlinkvalue(ph, i, prop, &v) != 0) v = 0.0;
    return v;
}

/** Stores the current hydraulic state as period k. */
static void record_hydraulics(EN_Project ph, Results *r, int k)
{
    int i;
    size_t on = (size_t)k * (size_t)r->nnodes;
    size_t ol = (size_t)k * (size_t)r->nlinks;
    Network *net = &ph->network;
    Hydraul *hyd = &ph->hydraul;

    for (i = 1; i <= r->nnodes; i++)
    {
        size_t o = on + (size_t)(i - 1);
        r->node[NF_HEAD][o]     = nodeval(ph, i, EN_HEAD);
        r->node[NF_PRESSURE][o] = nodeval(ph, i, EN_PRESSURE);
        r->node[NF_DEMAND][o]   = nodeval(ph, i, EN_DEMAND);
        if (r->ntype[i] == EN_JUNCTION)
        {
            r->node[NF_DEFICIT][o] = nodeval(ph, i, EN_DEMANDDEFICIT);
            if (r->hasEmitter[i]) r->node[NF_EMITTER][o] = nodeval(ph, i, EN_EMITTERFLOW);
            if (r->hasLeakage) r->node[NF_LEAKAGE][o] = nodeval(ph, i, EN_LEAKAGEFLOW);
        }
        if (r->ntype[i] == EN_TANK)
        {
            /* EN_TANKLEVEL returns the *initial* level in 2.3.5; use head - elevation. */
            r->node[NF_TANKLEVEL][o]  = r->node[NF_HEAD][o] - nodeval(ph, i, EN_ELEVATION);
            r->node[NF_TANKVOLUME][o] = nodeval(ph, i, EN_TANKVOLUME);
        }
    }
    for (i = 1; i <= r->nlinks; i++)
    {
        size_t o = ol + (size_t)(i - 1);
        int t = r->ltype[i];
        double h = linkval(ph, i, EN_HEADLOSS);
        r->link[LF_FLOW][o]     = linkval(ph, i, EN_FLOW);
        r->link[LF_VELOCITY][o] = linkval(ph, i, EN_VELOCITY);
        r->link[LF_HEADLOSS][o] = h;
        r->link[LF_STATUS][o]   = linkval(ph, i, EN_STATUS);
        r->link[LF_SETTING][o]  = linkval(ph, i, EN_SETTING);
        if (t == EN_PIPE || t == EN_CVPIPE)
        {
            /* Same definitions as EPANET's binary output file (output.c). */
            Slink *L = &net->Link[i];
            double q = hyd->LinkFlow[i];
            double dh;
            r->link[LF_UNITHEADLOSS][o] =
                (hyd->LinkStatus[i] <= CLOSED || L->Len <= 0.0) ? 0.0 :
                1000.0 * fabs(hyd->NodeHead[L->N1] - hyd->NodeHead[L->N2]) / L->Len;
            if (fabs(q) > TINY && L->Len > 0.0)
            {
                dh = fabs(hyd->NodeHead[L->N1] - hyd->NodeHead[L->N2]);
                r->link[LF_FRICTION][o] = 39.725 * dh * pow(L->Diam, 5) / L->Len / (q * q);
            }
        }
        else r->link[LF_UNITHEADLOSS][o] = h;
        if (t == EN_PUMP)
        {
            r->link[LF_ENERGY][o]    = linkval(ph, i, EN_ENERGY);
            r->link[LF_PUMPEFFIC][o] = 100.0 * linkval(ph, i, EN_PUMP_EFFIC);
            r->link[LF_PUMPSTATE][o] = linkval(ph, i, EN_PUMP_STATE);
        }
    }
}

static void record_quality(EN_Project ph, Results *r, int k)
{
    int i;
    size_t on = (size_t)k * (size_t)r->nnodes;
    size_t ol = (size_t)k * (size_t)r->nlinks;
    for (i = 1; i <= r->nnodes; i++)
        r->node[NF_QUALITY][on + (size_t)(i - 1)] = nodeval(ph, i, EN_QUALITY);
    for (i = 1; i <= r->nlinks; i++)
        r->link[LF_QUALITY][ol + (size_t)(i - 1)] = linkval(ph, i, EN_LINKQUAL);
}

/* ------------------------------------------------------------------------ */
/* Helpers                                                                    */
/* ------------------------------------------------------------------------ */

static const char *FLOW_UNITS[] = { "CFS", "GPM", "MGD", "IMGD", "AFD",
                                    "LPS", "LPM", "MLD", "CMH", "CMD", "CMS" };
static const char *FLOW_LABELS[] = { "cfs", "gpm", "mgd", "imgd", "afd",
                                     "L/s", "L/min", "ML/d", "m3/h", "m3/d", "m3/s" };
static const char *PRESS_LABELS[] = { "psi", "kPa", "m", "bar", "ft" };
static const char *LINK_TYPES[] = { "cvpipe", "pipe", "pump", "prv", "psv",
                                    "pbv", "fcv", "tcv", "gpv", "pcv" };
static const char *NODE_TYPES[] = { "junction", "reservoir", "tank" };

static char *dupstr(const char *s)
{
    size_t n = strlen(s);
    char *p = (char *)malloc(n + 1);
    if (p) memcpy(p, s, n + 1);
    return p;
}

static char *read_file(const char *path, size_t maxbytes, int *truncated)
{
    FILE *f = fopen(path, "rb");
    char *buf;
    size_t n;
    *truncated = 0;
    if (f == NULL) return NULL;
    buf = (char *)malloc(maxbytes + 1);
    if (buf == NULL) { fclose(f); return NULL; }
    n = fread(buf, 1, maxbytes, f);
    if (n == maxbytes && fgetc(f) != EOF) *truncated = 1;
    buf[n] = '\0';
    fclose(f);
    return buf;
}

/** Collects every "Error nnn: ..." line EPANET wrote into the report. */
static void collect_report_errors(Msgs *m, const char *rpt)
{
    const char *line = rpt;
    while (line && *line)
    {
        const char *eol = strchr(line, '\n');
        size_t n = eol ? (size_t)(eol - line) : strlen(line);
        const char *s = line;
        while (n > 0 && (*s == ' ' || *s == '\t')) { s++; n--; }
        if (n > 6 && strncmp(s, "Error ", 6) == 0)
        {
            char text[EN_MAXMSG + 1];
            int code = atoi(s + 6);
            size_t k = n < EN_MAXMSG ? n : EN_MAXMSG;
            memcpy(text, s, k);
            text[k] = '\0';
            while (k > 0 && (text[k - 1] == '\r' || text[k - 1] == ' ')) text[--k] = '\0';
            if (code > 0) add_error(m, code, text);
        }
        line = eol ? eol + 1 : NULL;
    }
}

static void write_series(SBuf *b, const char *name, const double *arr, const Results *r,
                         int count, int idx)
{
    int k;
    sb_puts(b, ",\"");
    sb_puts(b, name);
    sb_puts(b, "\":[");
    for (k = 0; k < r->stored; k++)
    {
        if (k) sb_putn(b, ",", 1);
        sb_num(b, arr[(size_t)k * (size_t)count + (size_t)(idx - 1)]);
    }
    sb_putn(b, "]", 1);
}

static void write_msgs(SBuf *b, const Msg *list, int n, int withTime)
{
    int i;
    sb_putn(b, "[", 1);
    for (i = 0; i < n; i++)
    {
        if (i) sb_putn(b, ",", 1);
        sb_printf(b, "{\"code\":%d,\"msg\":", list[i].code);
        sb_str(b, list[i].msg);
        if (withTime) sb_printf(b, ",\"t\":%ld", list[i].t);
        sb_putn(b, "}", 1);
    }
    sb_putn(b, "]", 1);
}

/* ------------------------------------------------------------------------ */
/* Public API                                                                 */
/* ------------------------------------------------------------------------ */

WALC_EXPORT int walc_epanet_version(void)
{
    int v = 0;
    EN_getversion(&v);
    return v;
}

WALC_EXPORT void walc_free(char *p)
{
    free(p);
}

static unsigned long g_counter = 0;

WALC_EXPORT char *walc_epanet_run(const char *inp_text, const char *tmp_dir, int flags)
{
    SBuf b = { NULL, 0, 0, 0 };
    Msgs *m = NULL;
    Results r;
    EN_Project ph = NULL;
    char base[MAXFNAME + 1], inpPath[MAXFNAME + 1], rptPath[MAXFNAME + 1];
    char id[EN_MAXID + 1];
    char *rpt = NULL;
    int rptTruncated = 0;
    int err, i, k, opened = 0, openCalled = 0;
    int nnodes = 0, nlinks = 0, flowUnits = EN_LPS, headForm = EN_HW, pressUnits = EN_METERS;
    int qualType = EN_NONE, traceNode = 0, qualRan = 0, us;
    char chemName[EN_MAXID + 1] = "", chemUnits[EN_MAXID + 1] = "";
    long dur = 0, rstep = 3600, rstart = 0, tstart = 0, t = 0, tstep = 0, rtime = 0;
    long nperAll = 0;
    int stride = 1, version = walc_epanet_version();
    double v;
    FILE *f;
    unsigned long uid;
    int stackmark = 0;

    memset(&r, 0, sizeof(r));
    m = (Msgs *)calloc(1, sizeof(Msgs));
    if (m == NULL) return dupstr("{\"ok\":false,\"errorCode\":101,\"errors\":[{\"code\":101,\"msg\":\"insufficient memory\"}],\"warnings\":[]}");

    /* ---- unique temp file names ---- */
    uid = (unsigned long)time(NULL) ^ ((unsigned long)(uintptr_t)&stackmark << 3);
    g_counter++;
    if (tmp_dir == NULL || tmp_dir[0] == '\0') tmp_dir = ".";
    snprintf(base, sizeof(base), "%s/walc_%lx_%lu", tmp_dir, uid, g_counter);
    snprintf(inpPath, sizeof(inpPath), "%s.inp", base);
    snprintf(rptPath, sizeof(rptPath), "%s.rpt", base);

    /* ---- write the input file ---- */
    f = fopen(inpPath, "wb");
    if (f == NULL) { add_error(m, 302, "Error 302: cannot write temporary input file"); goto finish; }
    if (inp_text) fwrite(inp_text, 1, strlen(inp_text), f);
    fclose(f);

    /* ---- open project ---- */
    if (EN_createproject(&ph) != 0 || ph == NULL) { add_error_code(m, 101); goto finish; }
    snprintf(ph->TmpHydFname, MAXFNAME, "%s.hyd", base);
    snprintf(ph->TmpOutFname, MAXFNAME, "%s.out", base);
    snprintf(ph->TmpStatFname, MAXFNAME, "%s.sta", base);

    openCalled = 1;
    err = EN_open(ph, inpPath, rptPath, "");
    if (err > 100) { add_error_code(m, err); goto finish; }
    if (err > 0) add_warning(m, err, -1, NULL);
    opened = 1;

    /* ---- network description ---- */
    EN_getcount(ph, EN_NODECOUNT, &nnodes);
    EN_getcount(ph, EN_LINKCOUNT, &nlinks);
    EN_getflowunits(ph, &flowUnits);
    if (EN_getoption(ph, EN_HEADLOSSFORM, &v) == 0) headForm = (int)v;
    if (EN_getoption(ph, EN_PRESS_UNITS, &v) == 0) pressUnits = (int)v;
    EN_getqualinfo(ph, &qualType, chemName, chemUnits, &traceNode);
    EN_gettimeparam(ph, EN_DURATION, &dur);
    EN_gettimeparam(ph, EN_REPORTSTEP, &rstep);
    EN_gettimeparam(ph, EN_REPORTSTART, &rstart);
    EN_gettimeparam(ph, EN_STARTTIME, &tstart);
    if (rstep <= 0) rstep = 3600;
    if (flowUnits < 0 || flowUnits > EN_CMS) flowUnits = EN_LPS;
    if (pressUnits < 0 || pressUnits > EN_FEET) pressUnits = EN_METERS;
    if (headForm < EN_HW || headForm > EN_CM) headForm = EN_HW;

    /* Make sure warnings/status lines reach the report file. */
    if (EN_getoption(ph, EN_STATUS_REPORT, &v) == 0 && v < 1.0)
        EN_setoption(ph, EN_STATUS_REPORT, 1.0);

    if (dur <= 0) nperAll = 1;
    else if (rstart > dur) nperAll = 0;
    else nperAll = (dur - rstart) / rstep + 1;

    {
        int doQual = (flags & WALC_FLAG_QUALITY) && qualType != EN_NONE;
        double perPeriod = (double)nnodes * (doQual ? 6 : 5) + (double)nlinks * (doQual ? 9 : 8);
        double total = perPeriod * (double)nperAll;
        if (total > WALC_MAX_VALUES)
        {
            stride = (int)ceil(total / WALC_MAX_VALUES);
            add_warning(m, WARN_DECIMATED, -1,
                "Result size limit reached: only every n-th reporting period is returned");
        }
    }
    if (!results_alloc(&r, nnodes, nlinks, (int)((nperAll + stride - 1) / stride)))
    {
        add_error_code(m, 101);
        goto finish;
    }
    for (i = 1; i <= nnodes; i++)
    {
        EN_getnodetype(ph, i, &r.ntype[i]);
        r.hasEmitter[i] = (r.ntype[i] == EN_JUNCTION && nodeval(ph, i, EN_EMITTER) > 0.0);
    }
    for (i = 1; i <= nlinks; i++)
    {
        EN_getlinktype(ph, i, &r.ltype[i]);
        if (linkval(ph, i, EN_LEAK_AREA) > 0.0 || linkval(ph, i, EN_LEAK_EXPAN) > 0.0)
            r.hasLeakage = 1;
    }

    /* ---- hydraulics, period by period ---- */
    {
        int doQual = (flags & WALC_FLAG_QUALITY) && qualType != EN_NONE;
        long kAll = 0;
        err = EN_openH(ph);
        if (err > 100) { add_error_code(m, err); goto finish; }
        err = EN_initH(ph, doQual ? EN_SAVE : EN_NOSAVE);
        if (err > 100) { add_error_code(m, err); EN_closeH(ph); goto finish; }
        rtime = rstart;
        do
        {
            t = 0;
            err = EN_runH(ph, &t);
            if (err > 100) { add_error_code(m, err); break; }
            if (err > 0) add_warning(m, err, t, NULL);
            if ((dur <= 0 && kAll == 0) || (dur > 0 && t >= rtime && rtime <= dur))
            {
                if (kAll % stride == 0 && r.stored < r.nper)
                {
                    r.times[r.stored] = t;
                    record_hydraulics(ph, &r, r.stored);
                    r.stored++;
                }
                kAll++;
                while (rtime <= t) rtime += rstep;
            }
            tstep = 0;
            err = EN_nextH(ph, &tstep);
            if (err > 100) { add_error_code(m, err); break; }
            if (err > 0) add_warning(m, err, t, NULL);
        } while (tstep > 0);
        EN_closeH(ph);

        /* ---- water quality (second pass over the saved hydraulics) ---- */
        if (doQual && m->fatal == 0)
        {
            int kq = 0;
            kAll = 0;
            err = EN_openQ(ph);
            if (err <= 100) err = EN_initQ(ph, EN_NOSAVE);
            if (err > 100) add_error_code(m, err);
            else
            {
                rtime = rstart;
                do
                {
                    t = 0;
                    err = EN_runQ(ph, &t);
                    if (err > 100) { add_error_code(m, err); break; }
                    if ((dur <= 0 && kAll == 0) || (dur > 0 && t >= rtime && rtime <= dur))
                    {
                        if (kAll % stride == 0 && kq < r.stored)
                        {
                            record_quality(ph, &r, kq);
                            kq++;
                        }
                        kAll++;
                        while (rtime <= t) rtime += rstep;
                    }
                    tstep = 0;
                    err = EN_nextQ(ph, &tstep);
                    if (err > 100) { add_error_code(m, err); break; }
                } while (tstep > 0);
                qualRan = (m->fatal == 0);
            }
            EN_closeQ(ph);
        }
    }

finish:
    /* ---- read the report (project stays open: IDs are still needed) ---- */
    if (ph != NULL && openCalled && ph->report.RptFile != NULL) fflush(ph->report.RptFile);
    if (!(flags & WALC_FLAG_NO_REPORT) || m->fatal)
    {
        rpt = read_file(rptPath, WALC_MAX_REPORT, &rptTruncated);
        if (rpt && m->fatal) collect_report_errors(m, rpt);
        if (rptTruncated) add_warning(m, WARN_REPORT_TRUNCATED, -1, "Report text truncated");
    }

    /* ---- JSON ---- */
    us = flowUnits <= EN_AFD;
    sb_printf(&b, "{\"ok\":%s,\"version\":%d,\"errorCode\":%d,\"errors\":",
              m->fatal ? "false" : "true", version, m->fatal);
    write_msgs(&b, m->errors, m->nerrors, 0);
    sb_puts(&b, ",\"warnings\":");
    write_msgs(&b, m->warnings, m->nwarnings, 1);
    sb_printf(&b, ",\"flowUnits\":\"%s\",\"headloss\":\"%s\",\"pressureUnits\":\"%s\"",
              FLOW_UNITS[flowUnits], headForm == EN_HW ? "H-W" : headForm == EN_DW ? "D-W" : "C-M",
              PRESS_LABELS[pressUnits]);
    sb_printf(&b, ",\"units\":{\"flow\":\"%s\",\"head\":\"%s\",\"pressure\":\"%s\",\"length\":\"%s\","
                  "\"diameter\":\"%s\",\"velocity\":\"%s\",\"unitHeadloss\":\"%s\",\"power\":\"kW\","
                  "\"volume\":\"%s\",\"quality\":",
              FLOW_LABELS[flowUnits], us ? "ft" : "m", PRESS_LABELS[pressUnits], us ? "ft" : "m",
              us ? "in" : "mm", us ? "ft/s" : "m/s", us ? "ft/kft" : "m/km", us ? "ft3" : "m3");
    {
        const char *qu = qualType == EN_AGE ? "hrs" : qualType == EN_TRACE ? "%" :
                         qualType == EN_CHEM ? chemUnits : "";
        sb_str(&b, qu);
        sb_puts(&b, "},\"quality\":{\"type\":");
        sb_str(&b, qualType == EN_CHEM ? "chem" : qualType == EN_AGE ? "age" :
                   qualType == EN_TRACE ? "trace" : "none");
        sb_puts(&b, ",\"units\":");
        sb_str(&b, qu);
        sb_puts(&b, ",\"chem\":");
        sb_str(&b, qualType == EN_CHEM ? chemName : "");
        sb_printf(&b, ",\"ran\":%s}", qualRan ? "true" : "false");
    }
    sb_printf(&b, ",\"startTime\":%ld,\"duration\":%ld,\"reportStep\":%ld,\"reportStart\":%ld,\"times\":[",
              tstart, dur, rstep, rstart);
    for (k = 0; k < r.stored; k++) sb_printf(&b, k ? ",%ld" : "%ld", r.times[k]);
    sb_puts(&b, "]");

    /* nodes */
    sb_puts(&b, ",\"nodes\":[");
    if (opened && r.times != NULL) for (i = 1; i <= nnodes; i++)
    {
        int ty = r.ntype[i];
        int fld;
        if (i > 1) sb_putn(&b, ",", 1);
        id[0] = '\0';
        EN_getnodeid(ph, i, id);
        sb_puts(&b, "{\"id\":");
        sb_str(&b, id);
        sb_printf(&b, ",\"type\":\"%s\",\"elev\":", NODE_TYPES[(ty >= 0 && ty <= 2) ? ty : 0]);
        sb_num(&b, nodeval(ph, i, EN_ELEVATION));
        for (fld = 0; fld < NF_COUNT; fld++)
        {
            if (fld == NF_DEFICIT && ty != EN_JUNCTION) { /* keep for all: zeros are meaningful */ }
            if ((fld == NF_TANKLEVEL || fld == NF_TANKVOLUME) && ty != EN_TANK) continue;
            if (fld == NF_EMITTER && !r.hasEmitter[i]) continue;
            if (fld == NF_LEAKAGE && (!r.hasLeakage || ty != EN_JUNCTION)) continue;
            if (fld == NF_QUALITY && !qualRan) continue;
            write_series(&b, NODE_FIELD_NAMES[fld], r.node[fld], &r, nnodes, i);
        }
        sb_putn(&b, "}", 1);
    }
    sb_puts(&b, "]");

    /* links */
    sb_puts(&b, ",\"links\":[");
    if (opened && r.times != NULL) for (i = 1; i <= nlinks; i++)
    {
        int ty = r.ltype[i];
        int n1 = 0, n2 = 0, fld;
        if (i > 1) sb_putn(&b, ",", 1);
        id[0] = '\0';
        EN_getlinkid(ph, i, id);
        sb_puts(&b, "{\"id\":");
        sb_str(&b, id);
        sb_printf(&b, ",\"type\":\"%s\",\"from\":", LINK_TYPES[(ty >= 0 && ty <= 9) ? ty : 1]);
        EN_getlinknodes(ph, i, &n1, &n2);
        id[0] = '\0';
        EN_getnodeid(ph, n1, id);
        sb_str(&b, id);
        sb_puts(&b, ",\"to\":");
        id[0] = '\0';
        EN_getnodeid(ph, n2, id);
        sb_str(&b, id);
        sb_puts(&b, ",\"length\":");
        sb_num(&b, ty == EN_PIPE || ty == EN_CVPIPE ? linkval(ph, i, EN_LENGTH) : 0.0);
        sb_puts(&b, ",\"diameter\":");
        sb_num(&b, ty == EN_PUMP ? 0.0 : linkval(ph, i, EN_DIAMETER));
        for (fld = 0; fld < LF_COUNT; fld++)
        {
            if (fld == LF_FRICTION && ty != EN_PIPE && ty != EN_CVPIPE) continue;
            if ((fld == LF_ENERGY || fld == LF_PUMPEFFIC || fld == LF_PUMPSTATE) && ty != EN_PUMP) continue;
            if (fld == LF_QUALITY && !qualRan) continue;
            write_series(&b, LINK_FIELD_NAMES[fld], r.link[fld], &r, nlinks, i);
        }
        sb_putn(&b, "}", 1);
    }
    sb_puts(&b, "]");

    /* energy (same arithmetic as EPANET's saveenergy(), without modifying the project) */
    sb_puts(&b, ",\"energy\":{\"pumps\":[");
    {
        double totalCost = 0.0, demandCharge = 0.0;
        if (opened && m->fatal == 0)
        {
            Network *net = &ph->network;
            double hdur = dur / 3600.0;
            for (k = 1; k <= net->Npumps; k++)
            {
                Spump *pump = &net->Pump[k];
                Senergy e = pump->Energy;
                double on = e.TimeOnLine, util, eff = e.Efficiency, kwf = e.KwHrsPerFlow,
                       avg = e.KwHrs, cost = e.TotalCost;
                if (hdur == 0.0) { util = on > 0.0 ? 1.0 : 0.0; cost *= 24.0; }
                else
                {
                    util = on / hdur;
                    if (on > 0.0) { eff /= on; kwf /= on; avg /= on; }
                    cost *= 24.0 / hdur;
                }
                if (ph->parser.Unitsflag == SI) kwf *= (1000.0 / LPSperCFS / 3600.0);
                else kwf *= (1.0e6 / GPMperCFS / 60.0);
                totalCost += cost;
                if (k > 1) sb_putn(&b, ",", 1);
                sb_puts(&b, "{\"id\":");
                sb_str(&b, net->Link[pump->Link].ID);
                sb_puts(&b, ",\"utilization\":");  sb_num(&b, util * 100.0);
                sb_puts(&b, ",\"avgEfficiency\":"); sb_num(&b, eff * 100.0);
                sb_puts(&b, ",\"kwhPerFlow\":");   sb_num(&b, kwf);
                sb_puts(&b, ",\"avgKw\":");        sb_num(&b, avg);
                sb_puts(&b, ",\"peakKw\":");       sb_num(&b, e.MaxKwatts);
                sb_puts(&b, ",\"costPerDay\":");   sb_num(&b, cost);
                sb_putn(&b, "}", 1);
            }
            demandCharge = ph->hydraul.Emax * ph->hydraul.Dcost;
        }
        sb_puts(&b, "],\"demandCharge\":");
        sb_num(&b, demandCharge);
        sb_puts(&b, ",\"totalCostPerDay\":");
        sb_num(&b, totalCost + demandCharge);
        sb_putn(&b, "}", 1);
    }

    /* flow balance + solver statistics */
    sb_puts(&b, ",\"balance\":{");
    if (opened && m->fatal == 0)
    {
        SflowBalance *fb = &ph->hydraul.FlowBalance;
        double qcf = ph->Ucf[FLOW];
        double s;
        sb_puts(&b, "\"totalInflow\":");    sb_num(&b, fb->totalInflow * qcf);
        sb_puts(&b, ",\"totalOutflow\":");  sb_num(&b, fb->totalOutflow * qcf);
        sb_puts(&b, ",\"consumerDemand\":"); sb_num(&b, fb->consumerDemand * qcf);
        sb_puts(&b, ",\"emitterDemand\":"); sb_num(&b, fb->emitterDemand * qcf);
        sb_puts(&b, ",\"leakageDemand\":"); sb_num(&b, fb->leakageDemand * qcf);
        sb_puts(&b, ",\"deficitDemand\":"); sb_num(&b, fb->deficitDemand * qcf);
        sb_puts(&b, ",\"storageDemand\":"); sb_num(&b, fb->storageDemand * qcf);
        sb_puts(&b, ",\"ratio\":");         sb_num(&b, fb->ratio);
        s = 0; EN_getstatistic(ph, EN_ITERATIONS, &s);    sb_puts(&b, ",\"iterations\":"); sb_num(&b, s);
        s = 0; EN_getstatistic(ph, EN_RELATIVEERROR, &s); sb_puts(&b, ",\"relativeError\":"); sb_num(&b, s);
        s = 0; EN_getstatistic(ph, EN_DEFICIENTNODES, &s); sb_puts(&b, ",\"deficientNodes\":"); sb_num(&b, s);
        s = 0; EN_getstatistic(ph, EN_DEMANDREDUCTION, &s); sb_puts(&b, ",\"demandReduction\":"); sb_num(&b, s);
        s = 0; EN_getstatistic(ph, EN_LEAKAGELOSS, &s);   sb_puts(&b, ",\"leakageLoss\":"); sb_num(&b, s);
        s = 0; EN_getstatistic(ph, EN_MASSBALANCE, &s);   sb_puts(&b, ",\"massBalance\":"); sb_num(&b, qualRan ? s : 0.0);
    }
    sb_puts(&b, "},\"report\":");
    sb_str(&b, (rpt && (!(flags & WALC_FLAG_NO_REPORT) || m->fatal)) ? rpt : "");
    sb_puts(&b, "}");

    /* ---- clean up ---- */
    free(rpt);
    results_free(&r);
    if (ph != NULL)
    {
        if (openCalled) EN_close(ph);   /* also frees data after a failed EN_open */
        EN_deleteproject(ph);
    }
    remove(inpPath);
    remove(rptPath);
    {
        char extra[MAXFNAME + 8];
        snprintf(extra, sizeof(extra), "%s.hyd", base); remove(extra);
        snprintf(extra, sizeof(extra), "%s.out", base); remove(extra);
        snprintf(extra, sizeof(extra), "%s.sta", base); remove(extra);
    }
    free(m);

    if (b.oom || b.p == NULL)
    {
        free(b.p);
        return dupstr("{\"ok\":false,\"version\":0,\"errorCode\":101,\"errors\":[{\"code\":101,\"msg\":\"insufficient memory\"}],\"warnings\":[]}");
    }
    return b.p;
}
