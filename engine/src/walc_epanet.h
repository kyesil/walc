/*
 * walc_epanet.h - Walculator shim on top of the OWA-EPANET 2.3 toolkit.
 *
 * One call runs a complete simulation of an EPANET .inp text and returns all
 * results as a UTF-8 JSON string. The JSON contract is documented in
 * engine/README.md.
 *
 * Thread safety: every call creates its own EPANET project and its own temp
 * files, so calls may run concurrently from different threads/isolates.
 */
#ifndef WALC_EPANET_H
#define WALC_EPANET_H

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define WALC_EXPORT __declspec(dllexport)
#elif defined(__GNUC__) || defined(__clang__)
#define WALC_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#else
#define WALC_EXPORT
#endif

/** Flag: also run the water quality solver (if the INP defines a quality type). */
#define WALC_FLAG_QUALITY   1
/** Flag: do not include the status report text in the JSON. */
#define WALC_FLAG_NO_REPORT 2

/**
 * Runs a full hydraulic (and optionally water quality) simulation.
 *   inp_text : EPANET input file contents (UTF-8 / ASCII)
 *   tmp_dir  : writable directory for temporary files (no trailing slash needed);
 *              NULL or "" means the current directory
 *   flags    : WALC_FLAG_* bit mask
 * Returns a malloc'ed JSON string; release it with walc_free(). Never returns
 * NULL unless the process is completely out of memory.
 */
WALC_EXPORT char *walc_epanet_run(const char *inp_text, const char *tmp_dir, int flags);

/** Frees a string returned by walc_epanet_run. */
WALC_EXPORT void walc_free(char *p);

/** EN_getversion(), e.g. 20305 for v2.3.5. */
WALC_EXPORT int walc_epanet_version(void);

#ifdef __cplusplus
}
#endif

#endif /* WALC_EPANET_H */
