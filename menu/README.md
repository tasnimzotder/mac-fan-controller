# Menu app

The packaged app uses the Blood menu. The existing SwiftUI views are compiled
only by standalone SwiftPM reference builds.

- `menu.blood` describes the three screens, controls, labels, layout and events.
- `plot.blood` computes chart ranges, normalized points and breaks for missing samples.
- `policy.blood` chooses whether a request runs locally, needs XPC or must be refused.
  It also decides when to renew a lease or query recovery.
- `BloodPanel.swift` renders the synchronous widget stream as AppKit controls.
  `MenuGraph.swift` draws the normalized points. The host owns window lifetime,
  data binding, settings, storage, notification handlers and the XPC connection.
- The library and the fan helper run in different processes. A UI redraw never
  writes to hardware. Selecting a mode goes through the app model and helper.

Run `make build` then `python3 tools/verify-bundle.py`. Verification uses a
temporary database and simulated fans, exercises all presets and checks history,
manual input, settings and recovery. For an interactive demo use `make demo`
with the installed app closed. No helper registration is needed for a demo.

Use `cd menu && blood test && blood check && blood lint` for policy and chart tests.
