# Mac Fan Controller

The Blood package builds as one static library. The linker removes unused
exports from each process. The helper has no AppKit or SQLite dependency.

## From a click to a fan write

1. `menu.blood` emits the controls for the active tab. The native renderer
   copies the labels and geometry before returning to AppKit.
2. `application.blood` handles actions and sensor samples. `policy.blood`
   decides whether to send a command, handle it locally or reject it.
   Live mode changes wait for a helper reply. Demo actions stay local.
3. The signed XPC connection grants one client a lease. `driver.blood`
   asks the daemon for one operation at a time. `session.blood` decides
   which operation comes next and verifies the firmware response.
4. `controller.blood` computes fan targets. `sensors.blood` lists candidate
   temperature keys by chip generation. The native adapter discovers which
   keys exist on this Mac and checks that each continues to respond.
5. Loss of the lease starts automatic recovery. The helper clears its marker
   only after stable readback. See [control design](../docs/CONTROL.md).

## History and tests

`storage.blood` defines the database statements. `plot.blood` computes ranges,
line breaks and preview data. The app owns the SQLite handle.

Run `make test` from the repository root. The firmware simulator exercises
the production Blood library with a virtual clock and two fans. It has no
connection to AppleSMC. Run `make build` and `python3 tools/verify-bundle.py`
to check signatures, executable dependencies, isolated settings and the five
offscreen menu previews.
