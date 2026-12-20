// Fallback backend for platforms with neither dart:io nor JS interop.
import 'epanet.dart';

/// Creates the platform backend (none available here).
Future<Epanet> createEpanetBackend() =>
    Future<Epanet>.error(const EpanetUnavailable('No EPANET backend for this platform'));

/// Whether this platform can host the engine.
bool epanetBackendSupported() => false;

/// Reason shown when [epanetBackendSupported] is false.
String epanetBackendUnsupportedReason() => 'No EPANET backend for this platform';
