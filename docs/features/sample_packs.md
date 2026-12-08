# Sample Packs (Discover → Samples)

Discover → Samples lists free sample packs and libraries from their publishers' own sites: the same catalog as the web's `/samples` page. Audio Bunny links out to each pack; it doesn't download or host the files.

## What it does

- Loads `GET /api/v1/sample_packs` (no sign-in needed) once when the tab opens. The response carries the packs and the genre and sound-type lists, in display order.
- Filters on the Mac: a sound-type menu (Drums, Loops, Vocals, Instruments, FX, MIDI), a genre menu, and a text search over name, publisher and description (`filterSamplePacks`).
- Each card shows the publisher, sample count when known, description, sound types, the license the publisher's page states (or "License: see publisher"), and whether it asks for an email or account. **Get Pack** opens the publisher's page in the browser.
- Loading and error states, with **Try Again**.

## Code

- `Sources/AudioBunny/SamplePacks.swift`: `SamplePack`, `SamplePackList`, `filterSamplePacks`, `APIClient.listSamplePacks()`, `SamplePacksView`.
- `Sources/AudioBunny/StoreView.swift`: `DiscoverView` shows `SamplePacksView` for the Samples tab.
- The catalog's source of truth is audiobunny-web's `rails/db/data/sample_packs.yml`.

## Tests

`Tests/AudioBunnyTests/SamplePacksTests.swift`: decoding the server response, and filtering by genre, sound type and text.

## Known limits

- Packs aren't installed into a sample folder for you. After downloading, add the folder in Library → Samples.
- Only free packs are listed today.

## History

- Implemented 2026-12-08, replacing the "coming soon" placeholder. Written in a cloud session that can't compile Swift: not built or tested until `make test` runs on a Mac.
