# Walculator

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-dark.svg">
  <img src="docs/brand/logo.svg" width="360" alt="Walculator logo">
</picture>

Free, open-source fluid calculations for pipes, pumps, gas lines, channels and tanks. Runs in the browser and on Android (iOS code is included but not built yet). Everything is calculated on your device; the installed app needs no connection. No ads, no tracking. Turkish and English.

**[Website and live demo](https://walc.yesil.dev)** · **[Open the app](https://walc.yesil.dev/app/)** · **[Support](https://walc.yesil.dev/donate?from=site)** · [Türkçe](README.tr.md)

<p>
  <img src="site/assets/shots/en-friction.png" width="400" alt="Friction loss module">
  <img src="site/assets/shots/en-network.png" width="400" alt="Pipe network solved with EPANET">
</p>

## What it does

| Module | Purpose |
| --- | --- |
| Friction loss | Build a line piece by piece: losses, velocities, pump head, tee branches, 3D or technical isometric drawing, material list, advice that shows the real gain |
| Pipe network | Draw a network and solve it with EPANET 2.3.5: pumps, valves, tanks, 24-hour runs, INP import and export |
| Pump | Duty point, NPSH, speed and impeller changes, series and parallel pumps, reading a curve from a picture |
| Single pipe | Solves pressure drop, flow, diameter or length |
| Gas line | Isothermal gas flow with seven equations, real-gas factor, choking |
| Channel and tank | Manning, weirs, tank volume, filling and draining times |
| Tools | Unit converter, gas properties, fluid, pipe, fitting and valve databases |

Reports come out as PDF, Excel and CSV.

## What it does not do

No looped gas networks, water hammer, two-phase flow or fire-code compliance checks. Results are for preliminary design; a qualified engineer must check anything that affects life or property. How results are tested, including known deviations: [docs/VALIDATION.md](docs/VALIDATION.md). What is planned: [docs/ROADMAP.md](docs/ROADMAP.md).

## Run it

You need [Flutter](https://docs.flutter.dev/get-started/install) (Dart 3.14 or later) and Node 20 or later.

```
npm install
npm run build      # site, app and admin panel -> dist/
npm run dev        # http://localhost:3000, app at /app/, panel at /panel/
```

Phone: `cd app && flutter run`. Release build: `flutter build appbundle` (Android; signing: `app/android/key.properties`) or `flutter build ipa` (needs a Mac).

Deploying, architecture and signing: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). Contributing: [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[GPL-3.0](LICENSE). The EPANET engine in `engine/third_party/epanet` is MIT licensed. Other components: [THIRD_PARTY.md](THIRD_PARTY.md).

Made by [yesil.dev](https://yesil.dev), together with Claude.
