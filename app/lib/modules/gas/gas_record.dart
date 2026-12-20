/// Gas database record (pure Dart, SI units). Instances live in `gas_data.dart` (generated).
library;

/// One gas of the built-in list.
///
/// Property rows are at 101.325 kPa a. Viscosity is not corrected for pressure (research F09-7,
/// product behaviour): it follows Sutherland's law anchored at [muRef] / [muRefTempC].
class GasRecord {
  const GasRecord({
    required this.id,
    required this.tr,
    required this.en,
    required this.formula,
    required this.molarMass,
    this.tcK,
    this.pcPa,
    this.omega,
    this.naturalGas = false,
    this.sg,
    required this.muRefTempC,
    required this.muRef,
    required this.sutherlandK,
    this.kTempsC = const [],
    this.kRef = const [],
    this.zTempsC = const [],
    this.zRef = const [],
    this.dB = const [],
    this.fixedViscosity = false,
    this.userDefined = false,
  });

  /// Stable id stored in project payloads.
  final String id;
  final String tr;
  final String en;
  final String formula;

  /// Molar mass, kg/mol.
  final double molarMass;

  /// Critical temperature (K), critical pressure (Pa abs) and acentric factor for Peng-Robinson
  /// (general knowledge constants; null for natural gas, which uses pseudo-critical correlations, and for
  /// user gases entered without critical data).
  final double? tcK;
  final double? pcPa;
  final double? omega;

  /// Natural gas defined by specific gravity [sg] (air = 1).
  final bool naturalGas;
  final double? sg;

  /// Viscosity anchor: [muRef] Pa·s at [muRefTempC] °C (0 for natural gas = correlation).
  final double muRefTempC;
  final double muRef;

  /// Sutherland constant, K.
  final double sutherlandK;

  /// Specific heat ratio k = cp/cv at 101.325 kPa a for the listed temperatures (°C).
  final List<double> kTempsC;
  final List<double> kRef;

  /// Reference compressibility at 101.325 kPa a (reference equation of state values from the tables).
  final List<double> zTempsC;
  final List<double> zRef;

  /// Second-virial correction (m³/mol) added to Peng-Robinson so that it reproduces [zRef] at
  /// 1 atm: B_ref − B_PR at [zTempsC].
  final List<double> dB;

  /// true: viscosity is the constant [muRef] at every temperature (user-defined gases, where only one
  /// value is known); false: Sutherland's law / natural-gas correlation.
  final bool fixedViscosity;

  /// true: a gas entered by the user ("My gases", mixtures), not one of the built-in list.
  final bool userDefined;

  String name(bool turkish) => turkish ? tr : en;
}
