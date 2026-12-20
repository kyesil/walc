import 'package:flutter/foundation.dart';

bool _registered = false;

/// Adds the EPANET (MIT) licence notice to Flutter's [LicenseRegistry] so it shows
/// up on the licences page. Idempotent; `Epanet.instance()` calls it automatically.
void registerEpanetLicense() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(<String>['EPANET 2.3 (OWA-EPANET)'], '$_epanetLicense\n\n$_epanetAuthors');
  });
}

// Verbatim from walc/engine/third_party/epanet/LICENSE (OWA-EPANET v2.3.5).
const String _epanetLicense = r'''MIT License

Copyright (c) 2019 (See AUTHORS)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice, list of authors, and this permission notice shall 
be included in all copies or substantial portions of the Software. 

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''';

// walc/engine/third_party/epanet/AUTHORS (names; e-mail addresses omitted).
const String _epanetAuthors = r'''# Authors ordered alphabetically.

Authors with Contributions in the Public Domain:
Lewis Rossman
Michael Tryby

Version 2.0
Lewis Rossman

Authors with Contributions Subject to Copyright (see LICENSE):
Except where noted.

Version 2.1
Jinduan Chen
Maurizio Cingi
Demetrios Eliades
Will Furnass
Milad Ghiami
Sam Hatchett
Mike Kane
Marios Kyriakou
Steffen Macke
Angela Marchi
Bryant McDonnell
Lew Rossman
Elad Salomons
Feng Shang
Yunier Soad
Tom Taxon
Michael Tryby (Contributions in the Public Domain)
James Uber
Hyoungmin Woo

Version 2.2
Demetrios Eliades
Sam Hatchett
Abel Heinsbroek
Marios Kyriakou
Lewis Rossman
Elad Salomons
Markus Sunela
Michael Tryby (Contributions in the Public Domain)

Version 2.3
Luke Butler
Demetrios Eliades
Sam Hatchett
Abel Heinsbroek
Robert Janke
Marios Kyriakou
Corey McNeish
0tkl
Lewis Rossman
Elad Salomons
Alex Sinske
Sahand Tashak
Yu Chun Tsao
James Uber
Oscar Vegas Niño
Dennis Zanutto''';
