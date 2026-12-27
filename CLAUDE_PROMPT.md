# Claude prompt: Tendon AR for iPhone / iPad (1.7.0)

Build a native iOS app (SwiftUI + ARKit/SceneKit, iOS 16+, iPhone and iPad) called **Tendon AR**, bundle ID
`com.ironaxis.tendonar`, version 1.7.0 build 1, Apple team J35LR8WZ6W. It is a faithful port of the Android app of the
same name (Google Play, version 1.7.0). Use XcodeGen (`project.yml`) and Swift Package Manager. The source in this zip is the
reference implementation; keep its structure (Core / UI / AR / Ads / Report) and do not introduce a new visual style.

## What the app does
Site engineers load post-tension tendon layout drawings (DXF) and check, on the slab, whether a drill / core point is clear of
the tendon ducts. The plan shows X tendons (red), Y tendons (blue) and a GA reference (grey). The user picks two reference
points A and B on the plan, opens the AR camera, stands over A and B on the real slab, and the app lays the ducts and keep-out
bands over the camera image and reads out the clearance under the centre cross.

## Look (same on Android and iOS)
- Colours: ink #18292D, page #F1F3F0, cards white, soft grey #E0E5E2 (buttons, switch), hairline #E6EAE7, muted text #4B5E60, teal #0A5D5C for the
  one main action and for values you can tap. Red, blue and grey are only the X, Y and GA drawings; green, orange and red are only results.
- One family: Roboto Condensed Regular and Bold (Android: sans-serif-condensed). Sizes 24, 16, 14, and 28 for the AR reading.
- Spacing 8 and 16. Cards radius 12, controls radius 10, buttons 48 tall, rows at least 56 tall. No outlines, no gradients, no shadows.
- Text left-aligned, sentence case, one-line titles, short labels. File names wrap, they are never cut. Every button and row has a pressed state.
- Dates in lists: Today, 07:05 / Yesterday, 23:50 / 3 Mar / 30 Dec 2026. Reports and photos: 27 Dec 2026, 18:30.
- Icon: slab grey, one X duct (red), one Y duct (blue), the drill point ring in the clear part.

## Screens
1. **Drawings**: title "Tendon AR" with the job name under it and Info on the right; a two-way switch Drawings / Plan; then grouped cards:
   Drawings (X tendons, Y tendons, GA plan: tap to add or change), Drilling limits (duct width, keep-out, slab thickness), Job (project, level),
   DXF reading (units, tendon layers), Recent (3 newest, then All drawings).
2. **Plan**: the plan in a card, a line saying what to pick next, Point A, Point B, Open AR view (main), PDF report, Clear points, then the banner slot.
   On iOS the banner is on this screen only.
3. **Tablet landscape**: controls in a left column (max 420 pt / 42 %), plan on the right.
4. **AR** (no ads): light top panel (reading 28 bold, details, step), centre reticle, light bottom panel: Set A, Set B, Back; after alignment Mark,
   Photo, Re-align, Done. Only the current step is the main button.
5. **Info**: version, device, camera permission, AR support, ads state, drawings and the hold-point note.

## Plan view
Pinch to zoom around the fingers, drag to pan, double-tap to fit, single tap picks A or B when in pick mode and snaps to the nearest
vertex within 40 pt (tendons and GA). Draws GA grey 0.8 pt, tendons 1.6 pt, A/B green dots with labels, marked points coloured by status with numbers.

## DXF reading (ASCII only; binary DXF/DWG rejected with a clear message)
HEADER ($INSUNITS), BLOCKS and ENTITIES; CR/LF/CRLF; blank values; padded group codes; UTF-8/UTF-16 BOM, else Windows-1252.
Entities: LINE, LWPOLYLINE, POLYLINE/VERTEX/SEQEND, CIRCLE, ARC (6° steps, 8–128 segments), SPLINE (fit points, else rational de Boor),
INSERT (scale, rotation, column/row arrays, layer 0 takes the insert layer, nesting depth 8), TEXT, MTEXT (formatting codes stripped).
Units: $INSUNITS 1 in, 2 ft, 4 mm, 5 cm, 6 m, else metres if the plan extent < 2000. Unit override auto / mm / m.
Default tendon layers: layers containing "tendon", else all except text/dim/title/border/frame/note/label/anno.
Profile values: texts matching `^(CL\s*)?\d{2,3}(\.\d+)?\*?$` = mm above soffit.

## Opening files
Files picker on the three load buttons; "Open in" / share sheet from WhatsApp, Mail and Files (Info.plist document type
com.autodesk.dxf + public.data as Alternate, LSSupportsOpeningDocumentsInPlace, UIFileSharingEnabled). Every received file is
checked (name/MIME/content), copied to Application Support/drawings (newest 30 kept) and the user chooses "Use NAME as:" X tendons /
Y tendons / GA, with a "(suggested)" role from the layer names (Latitude = X, Longitude = Y, Mesh or no tendon layer = GA).
Several files arriving together show an "Open drawings" confirm (Load / Choose roles / Change / Cancel).

## Calculations
Nearest tendon segment to a point; clearance = centreline distance − duct width / 2; status ON DUCT (< 0), KEEP OUT (< keep-out),
CLEAR. Nearest profile value of the same direction within 1.5 m; "above soffit" and, with slab thickness, "below top".
AR alignment: rotation about vertical + translation from A and B (no scale); note "A to B measured … mm, drawing … mm (± mm, %), level difference … mm";
warn when more than 75 mm or 1.5 % off. Opening AR needs tendons, A and B, and A-B ≥ 2 m.

## AR overlay (on the slab plane, drawn on top)
Keep-out bands (yellow 22 %), ducts (red / blue 85 %), GA lines (white 75 %), A/B crosses (green, 0.25 m), marked points (orange, 0.08 m).
Centre ray-cast to detected horizontal planes. Haptic warning when the status changes to KEEP OUT / ON DUCT. Mark adds a checked point.
Photo = camera + overlay with a white text box (project, reading, alignment note, date), saved to Photos and Files.

## PDF report (A4)
Title "Tendon clearance check for drill and core points", project, level, inputs (date, files, duct/keep-out, slab, A, B, alignment, points),
330 pt plan box, legend, point schedule (No, Drawing X, Drawing Y, Clear mm, Status coloured, Nearest, Profile CGS, Time),
footer with the hold point note, "Iron Axis Tendon AR, app by Iron Axis, Shahid PK" and page number. Saved to Documents/IronAxisTendonAR and shared.

## Ads
Google Mobile Ads 13.x + UMP 3.x via SPM. UMP consent, then one anchored adaptive banner on the Plan screen only, fixed reserved height
so nothing moves or is covered; respects safe areas. AdMob IDs in one place (`Config/Base.xcconfig`: the real iOS IDs for publisher pub-7031239607366443). Info.plist: GADApplicationIdentifier, SKAdNetworkItems (Google list), NSCameraUsageDescription,
NSPhotoLibraryAddUsageDescription. Privacy manifest: UserDefaults (CA92.1), file timestamps (C617.1), no tracking. Halal filtering in AdMob.

## Wording
Never say who built the app and never use test / tester / beta wording in user-facing text.
