# Claude prompt: Tendon AR for iPhone / iPad (1.6.1)

Build a native iOS app (SwiftUI + ARKit/SceneKit, iOS 16+, iPhone and iPad) called **Tendon AR**, bundle ID
`com.ironaxis.tendonar`, version 1.6.1 build 1, Apple team J35LR8WZ6W. It is a faithful port of the Android app of the
same name (Google Play, version 1.6.1). Use XcodeGen (`project.yml`) and Swift Package Manager. The source in this zip is the
reference implementation; keep its structure (Core / UI / AR / Ads / Report) and do not introduce a new visual style.

## What the app does
Site engineers load post-tension tendon layout drawings (DXF) and check, on the slab, whether a drill / core point is clear of
the tendon ducts. The plan shows X tendons (red), Y tendons (blue) and a GA reference (grey). The user picks two reference
points A and B on the plan, opens the AR camera, stands over A and B on the real slab, and the app lays the ducts and keep-out
bands over the camera image and reads out the clearance under the centre cross.

## Look (locked: copy Android 1.6 exactly)
- Colours: ink #18292D, paper #F7F8F5 (background), teal #0A5D5C (primary), muted #4B5E60, border #CAD6D4, dark grey #444444.
- Fonts (bundled): Roboto Condensed Regular/Bold for body text, Roboto Medium for buttons and the 26 pt screen title, Roboto Bold for 18 pt section headings.
- Buttons: 9 pt rounded rectangle, 1 pt border, white with ink text, or teal with white text when primary/selected; 13 pt; 44 pt tall.
- Header: "IRON AXIS  /  TENDON AR" (11 pt teal, letter-spaced), title ("Drawings" / "Plan overlay") with an "Info" button,
  then two tab buttons "Drawings" | "Plan overlay" (selected = teal).
- App icon and launch logo: the real Tendon AR icon (white square, grey frame, 3 red horizontal + 2 blue vertical bars, black cross).

## Screens
1. **Drawings tab** (home, NO ads): "Drawing files" with buttons GA plan / X tendons / Y tendons (Files picker) and the loaded file
   name next to each, a "Recent" button, "Project settings" (Duct width mm 75, Keep-out mm 100, Slab t mm, Project, Level / area;
   saved in UserDefaults), a RECENT DRAWINGS list (3 newest with Open, plus "All recent drawings (n)"), a white status strip
   (files, tendon counts, units, A/B, A-B distance, checked points) and the plan view below.
2. **Plan overlay tab**: the plan view, A/B text, buttons Ref A, Ref B, Layers, Units: auto/mm/m, then Open AR view (primary),
   PDF report, Clear points, then a fixed-height AdMob anchored adaptive banner slot (the only ad in the app).
3. **iPad landscape**: controls in a left column (max 420 pt / 42 %), plan on the right. iPhone stays portrait.
4. **AR screen** (full screen, no ads): light top panel (step text 13 pt, big reading 22 pt bold, detail 12 pt), centre reticle
   (circle + ticks, colour = status), dark bottom bar: Set A, Set B, Back; after alignment Mark, Photo, Re-align, Done.
5. **Info**: version/build, bundle, device, iOS, camera permission, ARKit support, ads state, status text and the hold-point note.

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
Several files arriving together show an "Open drawings" confirm (LOAD / CHOOSE ROLES / CHANGE / Cancel).

## Calculations
Nearest tendon segment to a point; clearance = centreline distance − duct width / 2; status ON DUCT (< 0), KEEP OUT (< keep-out),
CLEAR. Nearest profile value of the same direction within 1.5 m; "above soffit" and, with slab thickness, "below top".
AR alignment: rotation about vertical + translation from A and B (no scale); note "A-B measured … vs drawing … (± mm, %) · level diff";
warn when more than 75 mm or 1.5 % off. Opening AR needs tendons, A and B, and A-B ≥ 2 m.

## AR overlay (on the slab plane, drawn on top)
Keep-out bands (yellow 22 %), ducts (red / blue 85 %), GA lines (white 75 %), A/B crosses (green, 0.25 m), marked points (orange, 0.08 m).
Centre ray-cast to detected horizontal planes. Haptic warning when the status changes to KEEP OUT / ON DUCT. Mark adds a checked point.
Photo = camera + overlay with a white text box (project, reading, alignment note, date), saved to Photos and Files.

## PDF report (A4)
Title "TENDON CLEARANCE CHECK — DRILL / CORE POINTS", project · level, inputs (date, files, duct/keep-out, slab, A, B, alignment, points),
330 pt plan box, legend, point schedule (No, Drawing X, Drawing Y, Clear mm, Status coloured, Nearest, Profile CGS, Time),
footer with the hold point note, "Iron Axis Tendon AR · app by Iron Axis — Shahid PK" and page number. Saved to Documents/IronAxisTendonAR and shared.

## Ads
Google Mobile Ads 13.x + UMP 3.x via SPM. UMP consent, then one anchored adaptive banner on the Plan overlay tab only, fixed reserved height
so nothing moves or is covered; respects safe areas. AdMob IDs in one place (`Config/Base.xcconfig`, Google test IDs until real iOS IDs
exist for publisher pub-7031239607366443). Info.plist: GADApplicationIdentifier, SKAdNetworkItems (Google list), NSCameraUsageDescription,
NSPhotoLibraryAddUsageDescription. Privacy manifest: UserDefaults (CA92.1), file timestamps (C617.1), no tracking. Halal filtering in AdMob.

## Wording
Never say who built the app and never use test / tester / beta wording in user-facing text.
