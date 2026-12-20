# Contributing

Bug reports, calculation checks, translations and code are welcome, in Turkish or English.

**A result looks wrong?** Open an issue with the inputs, the result you got, the result you expected and its source (book page, standard, hand calculation). Attach the exported project or INP file if you can.

**Code**

1. Open an issue first for anything bigger than a small fix.
2. Keep calculations separate from screens and in SI units.
3. A new or changed formula needs its source in a comment and a test against a published or hand-worked value. Do not widen a tolerance to make a test pass; record the deviation in `docs/VALIDATION.md`.
4. Every visible text needs Turkish and English: `t('Boru', 'Pipe')`.
5. Saved projects from older versions must still open.
6. Run `flutter analyze`, `flutter test`, `node scripts/epanet-test.mjs` and `node scripts/api-test.mjs`.

Do not copy tables, text or pictures from commercial software or from standards you may not redistribute.

By contributing you agree that your work is published under GPL-3.0.
