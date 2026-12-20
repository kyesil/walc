/// User-level custom gases ("Gazlarım / My gases"): stored in the shared user database
/// ([UserDb], kind [userGasKind]) so they are available in every gas line project and in the gas
/// properties tool on this device, and travel with the Databases tool's JSON export/import.
///
/// Item map (JSON-safe, SI): `id` (UserDb id), `name`, `v` schema version (1), `molarMass` kg/mol,
/// `viscosity` Pa·s, `k` cp/cv or null (unknown). Optional keys (absent = not given, as in older items):
/// `tc` K + `pc` Pa abs critical point, `omega` acentric factor, `muT` K reference temperature of the
/// viscosity + `suth` K Sutherland constant (absent: viscosity constant over temperature), `mix`
/// [{`id`, `y`}] composition of a gas built from a mixture.
///
/// Projects keep their own copy of the gas (`cName`/`cM`/`cMu`/`cK`/… in the gas payload) plus the user gas
/// id (`uid`), so a project still opens unchanged on a device without that user gas, and older projects
/// with a per-project custom gas (no `uid`) load exactly as before.
library;

import '../../data/db/user_db.dart';
import 'gas_core.dart';
import 'gas_mix.dart' show MixPart;

/// UserDb kind of the user gases.
const String userGasKind = 'gas';

/// Prefix of a user gas id where it shares an id space with built-in gases (gas properties tool).
const String userGasRefPrefix = 'user:';

/// One user-defined gas.
class UserGas {
  const UserGas({
    this.id = '',
    required this.name,
    required this.molarMass,
    required this.viscosity,
    this.k,
    this.tcK,
    this.pcPa,
    this.omega,
    this.muRefK,
    this.sutherlandK,
    this.mix,
  });

  /// UserDb id ('' before the first save).
  final String id;
  final String name;

  /// Molar mass, kg/mol.
  final double molarMass;

  /// Dynamic viscosity, Pa·s: at [muRefK] when a Sutherland constant is given, otherwise constant.
  final double viscosity;

  /// Specific heat ratio cp/cv; null = unknown.
  final double? k;

  /// Critical temperature (K) and pressure (Pa abs): both or none. Acentric factor: needs both.
  final double? tcK, pcPa, omega;

  /// Reference temperature (K) of [viscosity] and Sutherland constant (K): both or none.
  final double? muRefK, sutherlandK;

  /// Composition (mole fractions) when the values come from the mixture builder.
  final List<MixPart>? mix;

  /// T_c and P_c are known: a Z model can use them (Peng-Robinson also needs ω).
  bool get hasCritical => tcK != null && pcPa != null;

  /// Viscosity follows Sutherland's law (otherwise constant).
  bool get hasSutherland => muRefK != null && sutherlandK != null;

  /// Specific gravity G = M/M_air.
  double get sg => molarMass / mAir;

  /// Whether the values are physically usable (positive M and μ, k > 1 when given; optional data complete
  /// and positive).
  bool get valid =>
      molarMass.isFinite &&
      molarMass > 0 &&
      viscosity.isFinite &&
      viscosity > 0 &&
      (k == null || (k!.isFinite && k! > 1)) &&
      (tcK == null) == (pcPa == null) &&
      (tcK == null || (tcK!.isFinite && tcK! > 0 && pcPa!.isFinite && pcPa! > 0)) &&
      (omega == null || (tcK != null && omega!.isFinite && omega! > -1 && omega! < 2)) &&
      (muRefK == null) == (sutherlandK == null) &&
      (muRefK == null || (muRefK!.isFinite && muRefK! > 0 && sutherlandK!.isFinite && sutherlandK! >= 0));

  /// Parses a stored item; null when it is not a usable gas (wrong types or non-physical values). Unusable
  /// optional data (incomplete or non-physical critical point, Sutherland data) is dropped, the gas stays.
  static UserGas? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = raw['molarMass'], mu = raw['viscosity'], k = raw['k'];
    if (m is! num || mu is! num || (k != null && k is! num)) return null;
    double? pos(String key) {
      final v = raw[key];
      return v is num && v.isFinite && v > 0 ? v.toDouble() : null;
    }

    final tc = pos('tc'), pc = pos('pc'), muT = pos('muT');
    final w = raw['omega'], s = raw['suth'];
    final crit = tc != null && pc != null;
    final suth = muT != null && s is num && s.isFinite && s >= 0;
    final g = UserGas(
      id: raw['id'] is String ? raw['id'] as String : '',
      name: raw['name'] is String ? (raw['name'] as String).trim() : '',
      molarMass: m.toDouble(),
      viscosity: mu.toDouble(),
      k: (k as num?)?.toDouble(),
      tcK: crit ? tc : null,
      pcPa: crit ? pc : null,
      omega: crit && w is num && w > -1 && w < 2 ? w.toDouble() : null,
      muRefK: suth ? muT : null,
      sutherlandK: suth ? s.toDouble() : null,
      mix: mixFromJson(raw['mix']),
    );
    return g.valid ? g : null;
  }

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'name': name,
        'v': 1,
        'molarMass': molarMass,
        'viscosity': viscosity,
        'k': k,
        if (tcK != null) 'tc': tcK,
        if (pcPa != null) 'pc': pcPa,
        if (omega != null) 'omega': omega,
        if (muRefK != null) 'muT': muRefK,
        if (sutherlandK != null) 'suth': sutherlandK,
        if (mix != null) 'mix': mixToJson(mix!),
      };

  /// Composition ↔ JSON list [{`id`, `y`}]; null when absent or unusable.
  static List<MixPart>? mixFromJson(Object? raw) {
    if (raw is! List) return null;
    final out = <MixPart>[
      for (final e in raw)
        if (e is Map && e['id'] is String && e['y'] is num && (e['y'] as num) > 0)
          (id: e['id'] as String, y: (e['y'] as num).toDouble()),
    ];
    return out.isEmpty ? null : out;
  }

  static List<Map<String, dynamic>> mixToJson(List<MixPart> mix) =>
      [for (final p in mix) {'id': p.id, 'y': p.y}];

  UserGas copyWith({String? id, String? name, double? molarMass, double? viscosity, double? k, bool clearK = false}) =>
      UserGas(
        id: id ?? this.id,
        name: name ?? this.name,
        molarMass: molarMass ?? this.molarMass,
        viscosity: viscosity ?? this.viscosity,
        k: clearK ? null : (k ?? this.k),
        tcK: tcK,
        pcPa: pcPa,
        omega: omega,
        muRefK: muRefK,
        sutherlandK: sutherlandK,
        mix: mix,
      );

  static bool _sameMix(List<MixPart>? a, List<MixPart>? b) {
    if (a == null || b == null) return a == null && b == null;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Same physical definition (name and every property), ignoring the id.
  bool sameAs(UserGas o) =>
      name == o.name &&
      molarMass == o.molarMass &&
      viscosity == o.viscosity &&
      k == o.k &&
      tcK == o.tcK &&
      pcPa == o.pcPa &&
      omega == o.omega &&
      muRefK == o.muRefK &&
      sutherlandK == o.sutherlandK &&
      _sameMix(mix, o.mix);

  /// Fluid for the pipe solver at [tK]. Without critical data the solver gets only M, μ and k, as for any
  /// custom gas; with it the record is passed on, so the Z models use the gas's own critical point and k
  /// gets the same pressure correction (at [pPa]) as the listed gases.
  GasFluid toFluid(double tK, {double pPa = pStdAtm}) => hasCritical
      ? GasFluid.fromRecord(toRecord(), tK, pPa: pPa)
      : GasFluid(molarMass: molarMass, viscosity: gasViscosity(toRecord(), tK), k: k);

  /// Record for the gas properties calculator: viscosity constant or by Sutherland's law, k as entered,
  /// critical data when given (without it the default Z method is the ideal gas).
  GasRecord toRecord() => GasRecord(
        id: '$userGasRefPrefix$id',
        tr: name,
        en: name,
        formula: '',
        molarMass: molarMass,
        tcK: tcK,
        pcPa: pcPa,
        omega: omega,
        muRefTempC: (muRefK ?? 288.15) - 273.15,
        muRef: viscosity,
        sutherlandK: sutherlandK ?? 0,
        fixedViscosity: !hasSutherland,
        userDefined: true,
        kTempsC: k == null ? const [] : const [15],
        kRef: k == null ? const [] : [k!],
      );
}

/// All usable user gases of [db] (invalid items are skipped), in insertion order.
List<UserGas> userGasesOf(UserDb db) => [
      for (final raw in db.items(userGasKind)) ?UserGas.fromJson(raw),
    ];

/// The user gas with [id], or null.
UserGas? userGasById(UserDb db, String id) => UserGas.fromJson(db.item(userGasKind, id));

/// Saves [g]: adds it when its id is empty or unknown, otherwise replaces the stored one.
/// Returns the stored gas (with its id).
Future<UserGas> saveUserGas(UserDb db, UserGas g) async {
  final stored = g.id.isEmpty
      ? await db.addItem(userGasKind, g.toJson())
      : await db.upsertItem(userGasKind, g.toJson());
  return UserGas.fromJson(stored) ?? g.copyWith(id: stored['id'] as String?);
}

/// Deletes the user gas [id]; projects that use it keep their own copy.
Future<bool> deleteUserGas(UserDb db, String id) => db.removeItem(userGasKind, id);
