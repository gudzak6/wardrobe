# Rotation

A native iOS wardrobe and styling app. This version is the foundation: design system, tab navigation, a local closet, and a demo wardrobe you can dress without any cloud account.

## Run it

1. Open `wardrobeAI.xcodeproj` in Xcode 26.
2. Choose an iPhone simulator (iOS 17 or later).
3. Run the Rotation scheme.
4. On the last intro screen, tap **Explore the demo wardrobe**.

The demo closet is stored on the device with SwiftData and does not need an account. Outfit suggestions are deterministic and use only the clothes in that closet.

Email sign-in uses Supabase. Copy `wardrobeAI/Resources/Supabase.example.plist` to `wardrobeAI/Resources/Supabase.plist` and fill in the project URL and publishable key. That plist is gitignored. The app stores the session in the Keychain and refreshes it through the Supabase Swift client. Do not put a service-role key in the plist.

## What is included

- Warm, editorial interface with light and dark mode.
- Tabs: Today, Closet, Add, AI Stylist, Profile.
- 98 photographed garments bundled from `wardrobeAI/closet`, labeled for the demo.
- Closet grid, search, filters, item details, editing, archive, and delete.
- Add by camera, photo library, product screenshot, or manual entry. A signed-in account can send the photograph to the styling service, and you confirm the details.
- Today and AI Stylist build outfits from real closet items. There are no generated clothing images and no invented pieces. Signed-in styling uses the server. The demo closet stays on the device.
- Save, favorite, duplicate, delete, and mark outfits as worn.
- Local style preferences, appearance, wardrobe stats, and a reset for the demo closet.

The demo has tops, bottoms, and outerwear. It does not include shoes. Recommendations say so instead of filling the gap with a fictional pair.

## Credentials, later

Cloud sync and model calls stay off the device:

| Service | Where it belongs | Needed now |
| --- | --- | --- |
| Supabase URL and publishable key | `wardrobeAI/Resources/Supabase.plist`, gitignored | Yes, for email sign-in |
| Supabase service-role key | Server only. Never in the app. | No |
| Gemini API key | Project `.env` for the one-time photo script. Supabase secret `GEMINI_API_KEY` for the Edge Functions. Never in the app. | Yes, outside the app |
| Sign in with Apple | Apple capability plus Supabase Auth | No |

`supabase/migrations/0001_initial.sql` is the Postgres schema and row-level security. Apply it before signed-in closet sync can store anything. The iOS app does not apply it.

## Clothing analysis

The photographs in `wardrobeAI/closet` are cataloged by a local script. It reads `GEMINI_API_KEY` from `.env` or `wardrobeAI/.env` and writes `wardrobeAI/Resources/Wardrobe/wardrobe_inventory.json`. A photograph is skipped once its file hash has a cached Gemini result. Copies of each response live in `data/gemini_cache`, which is gitignored. The current catalog was written with `gemini-3.1-flash-lite`, reusing the earlier `gemini-3.8-flash` results. Outfit requests use `gemini-3.5-flash-lite` unless `GEMINI_MODEL` is set.

```bash
python3 scripts/initialize_wardrobe.py --analyze-only
```

Runtime requests from the app go to the `analyze-clothing` and `generate-outfits` Edge Functions. Those functions read `GEMINI_API_KEY` from Supabase secrets and require a signed-in user. Deploy them with:

```bash
supabase functions deploy analyze-clothing generate-outfits --project-ref wihonyosxzueuagjghsr
```

## Today's Edit

Today shows three looks each day: Reliable, Elevated, and Discovery. You can pick an occasion. All three looks come from one `generate-outfits` request in `daily` mode. The request sends the structured inventory, weather, and feedback history, not photographs. The app checks every returned clothing ID against the closet before it shows a look. When Gemini is unavailable, or a look fails the check, the on-device stylist fills that slot, and the screen says where each look came from.

Looks are cached in SwiftData for each wardrobe, day, and occasion. Gemini runs on the first visit of the day, when you ask for new looks, or when you refine a single look. If a piece is archived, deleted, or edited, only the affected looks are repaired, on the device.

Weather uses WeatherKit when the app has the WeatherKit capability and location permission. Otherwise, choose Cold, Cool, Mild, Warm, or Hot from the weather menu. To turn on live weather, add the WeatherKit capability to the app target and enable WeatherKit for the App ID in the Apple Developer portal.

## Tests

The `wardrobeAITests` target checks that the demo catalog is consistent, that recommendations only reference real clothing IDs, and that seeding the local store does not duplicate the demo.
