# Morning capture guide — PhantomScan 3D (10 minutes)

App **PhantomScan 3D** is already installed on `svin` (iPhone 17, no LiDAR), bundle `com.cvfinals.stream3dcapture`. It replaced the old floor-plan app; the old `Documents/scans` / old `captures` folders are ignored. PhantomScan writes to **`Documents/captures3d/`** and reads models from **`Documents/models/`**. Two sample models (`rock_medium.usdz`, `rock_full.usdz`) are already in `Documents/models/` — open **Models → tap rock_medium.usdz** to confirm 3D viewing works before scanning.

If the app is missing or was deleted, reinstall:

```bash
cd ~/projects/phantomscan/ios
xcodegen generate
xcodebuild -project PhantomScan3D.xcodeproj -scheme PhantomScan3D \
  -destination 'platform=iOS,id=00008150-000915863428C01C' \
  -allowProvisioningUpdates -configuration Debug build
xcrun devicectl device install app --device svin \
  "$(ls -d ~/Library/Developer/Xcode/DerivedData/PhantomScan3D-*/Build/Products/Debug-iphoneos/PhantomScan3D.app | head -1)"
xcrun devicectl device process launch --terminate-existing --device svin com.cvfinals.stream3dcapture
```

## A. Object scan (main demo, ~5 minutes)

Pick 3 objects if possible; at least one is enough for the defence:

- a textured tabletop object: shoe, printed mug/box, toy, sculpture, rock, backpack
- good, even light; avoid transparent, mirror-like or plain white objects
- place it on a table/chair you can walk around; clear the background a little

Measure the **longest dimension** with a ruler/tape (e.g. 24.0 cm). Write it down.

For each object:

1. Open **PhantomScan 3D**. On the **Scan** tab choose **OBJECT**.
2. Aim at the object; hold the phone upright, about 40–60 cm away, object centred inside the white square/circle guide.
3. Tap **START CAPTURE · 36 PHOTOS**. Photos start automatically every 0.68 s (~24 s total).
4. Walk a slow, steady full circle around the object (keep the object in the guide; stay at similar distance; keep the phone at about chest/eye height, slight downward tilt). The orange ring fills as photos are taken.
5. At 36 photos the app stops and says **CAPTURE SAVED**. If you want a second pass (top/bottom), tap **NEW CAPTURE** and repeat tilted slightly down/up — each session is saved separately.
6. Optional: record the screen (Control Center → Screen Recording) during one orbit and AirDrop the video to the Mac for the demo.

### Pull + reconstruct on the Mac

```bash
cd ~/projects/phantomscan
tools/pull_captures.sh
# sessions are listed, e.g. data/phone_captures/captures3d/20261217-081530_object

# reconstruct medium (~80-120 s) and rescale with the measured longest dimension in metres
tools/process_capture.sh data/phone_captures/captures3d/<SESSION_ID> <object-name> medium 0.240

# push the USDZ back to the phone so it shows up in Models
xcrun devicectl device copy to --device svin \
  --source out/models/<object-name>.usdz \
  --domain-type appDataContainer --domain-identifier com.cvfinals.stream3dcapture \
  --destination Documents/models/<object-name>.usdz

# web viewer
python3 -m http.server 8138 -d web
# open http://127.0.0.1:8138/viewer.html?src=./models/<object-name>.glb
```

On the phone: **Models** tab → pull to refresh by leaving/re-entering or reopening the app → tap `<object-name>.usdz` → drag to orbit, pinch to zoom, test WIREFRAME and AR QUICK LOOK.

If reconstruction fails: check lighting/blur/motion, ensure the object fills about half the guide and has visible texture; try another capture pass; 36 photos with 2/3 overlap is recommended.

## B. Room walk (optional WeScan-style room scan, ~1 minute)

1. Scan tab → choose **ROOM**.
2. Start near a doorway, tap **START CAPTURE · 48 PHOTOS** (0.85 s apart ≈ 41 s).
3. Walk slowly through the room, panning smoothly left/right across walls, corners and furniture; keep moving and overlap every view by about two-thirds. Avoid pointing only at blank white walls.
4. Pull with `tools/pull_captures.sh`; reconstruct with `tools/process_capture.sh <session> room_a medium` (no scale argument; scale is arbitrary without depth). A textured room gives a 3D room mesh; blank walls and windows are the failure case.

## C. Send back

- `data/phone_captures` folder (or zip it)
- measured longest dimension per object (metres or cm)
- optional screen recording (AirDrop to Mac → save as `out/PhantomScan_Demo.mp4`)
- if something failed, note what the screen said (status line / error)

I will add the real phone-captured object results to the paper/poster and swap the demo video.
