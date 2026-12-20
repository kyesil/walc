# Development

## Layout

| Path | Content | Source |
| --- | --- | --- |
| `/`, `/tr/` | Website with the live demo, one static page per language (written by `node site/tools/build.mjs`) | `site/` |
| `/app/` | Flutter web app (same code on Android and iOS) | `app/` |
| `/panel/` | Admin panel | `panel/` |
| `/api/` | Optional sync API (one serverless function) | `api/`, `server/` |
| build input | EPANET 2.3.5, compiled to WebAssembly and to a native library | `engine/` |

The app calculates everything on the device. Signing in is optional and only adds sync and team workspaces; the last edit wins. Each module lives in `app/lib/modules/<id>/`, is registered in `app/lib/modules/registry.dart`, and keeps its data in `Project.ext`. Values are stored in SI units and converted for display. Name, version and links are in `app/lib/core/app_info.dart`.

The prebuilt engine is in `app/web/epanet/`, so you only need Emscripten to change it ([engine/README.md](../engine/README.md)). Android and iOS compile the same C sources through `app/hook/build.dart`.

## Tests

```
cd app && flutter analyze && flutter test
node scripts/epanet-test.mjs    # engine against reference and hand-checked cases
node scripts/api-test.mjs       # API with an embedded database
```

Run the two `node` commands from the repository root.

## Deploy to Vercel

1. Create a project from this repository. `vercel.json` defines the build, which downloads Flutter the first time.
2. Set `DATABASE_URL` to any PostgreSQL server. The API uses the standard protocol through `pg`, and the schema is created on the first request. With a hosted database, use its pooled connection string.
3. Add `JWT_SECRET`, a long random value (see `.env.example`). `DONATE_URL` is optional and sets where `/donate` leads.
4. Add `ADMIN_EMAIL` and `ADMIN_PASSWORD` (12 characters or more). This account becomes the system administrator. Nobody becomes one by registering. To change the password, change the variable and redeploy; old sessions end.
5. Connect your domain. If it is not `walc.yesil.dev`, change `siteUrl` in `app_info.dart`.

On any other host, always set `JWT_SECRET`. Without it the server makes a random key at each start and everyone is signed out when it restarts.

## Android signing

Create a key and `app/android/key.properties` (both stay out of git):

```
storeFile=/absolute/path/upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Without that file a release build is signed with the debug key, which is fine for your own phone but not for a store.
