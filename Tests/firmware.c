// Exercise the exact static-library ABI used by the signed daemon. This binary
// links no IOKit code. Time advances only when Blood requests a delay.
#include <assert.h>
#include <math.h>
#include <stdio.h>

#include "mfc.h"

static struct {
  double clock, unlocked, mode[2], target[2], released;
  bool marker, deny, stuck, drop, hot, cancel;
  int writes, restores;
} sim;
static mfc_Session state;
static mfc_Fan fans[9];
void mfc_io(const mfc_Session* s, mfc_Input* in, mfc_Sizes* sizes,
            mfc_Fan* rows, size_t capacity, double* temps, size_t nt,
            mfc_Reading* reads, size_t nr) {
  assert(capacity >= 2 && nt >= 2 && nr >= 2);
  sim.clock += s->wait + .001;
  int i = (int)s->index;
  in->ok = true;
  switch (in->reply) {
    case 2:
    case 7:
      sizes->fans = sizes->sensors = 2;
      in->sample_time = sim.clock;
      in->complete = !sim.drop;
      temps[0] = 55;
      temps[1] = sim.hot ? 96 : 65;
      for (int j = 0; j < 2; j++) {
        rows[j].low = 2000;
        rows[j].high = 6000 + j * 500;
        rows[j].rpm = 2300;
      }
      break;
    case 3:
      sim.marker = in->ok = !sim.deny;
      break;
    case 4:
    case 9:
    case 11:
      sizes->readings = 2;
      for (int j = 0; j < 2; j++)
        reads[j] = (mfc_Reading){sim.mode[j], sim.target[j], 6000 + j * 500};
      break;
    case 5:
      assert(sim.marker && i < 2);
      if (!sim.unlocked)
        in->ok = false;
      else {
        assert(sim.clock - sim.unlocked >= 3);
        sim.mode[i] = 1;
      }
      break;
    case 6:
      assert(sim.marker);
      sim.unlocked = sim.clock;
      break;
    case 8:
      assert(sim.marker && sim.mode[i] == 1 && s->effective >= 2000 &&
             s->effective <= 6000 + i * 500);
      sim.target[i] = s->effective;
      sim.writes++;
      break;
    case 10:
      sim.restores++;
      if (!sim.stuck) {
        sim.released = sim.clock;
        sim.mode[0] = 0;
        sim.mode[1] = 3;
        sim.unlocked = 0;
      }
      break;
    case 12:
      assert(!sim.unlocked && sim.clock - sim.released >= 1.5);
      sim.marker = false;
      break;
  }
  in->unlock = sim.unlocked ? 1 : 0;
  in->now = sim.clock;
  in->cancelled = sim.cancel;
  sizes->count = 2;
}
static void drive(int event, int mode) {
  double manual[] = {.15, .85}, temps[32] = {0};
  mfc_Reading reads[9] = {0};
  mfc_Sizes sizes = {0};
  assert(mfc_drive(&state, &sizes, event, mode, manual, 2, fans, 9, temps, 32,
                   reads, 9) == 1);
  assert(!blood_last_trap_code());
}
int main(void) {
  sim.deny = true;
  drive(0, 1);
  assert(!sim.writes && !sim.marker && state.failed);
  sim.deny = false;
  for (int mode = 1; mode <= 5; mode++) {
    drive(0, mode);
    assert(state.owned && sim.marker && state.mode == mode && !state.failed);
    sim.clock += 1;
    drive(-1, 0);
    assert(state.owned);
    sim.hot = true;
    drive(-1, 0);
    assert(sim.target[0] == 6000 && sim.target[1] == 6500);
    sim.hot = false;
    drive(-2, 0);
    assert(!state.owned && !sim.marker && !state.recovery);
  }
  drive(0, 1);
  sim.clock += 8;
  drive(-1, 0);
  assert(!state.owned && !sim.marker);
  drive(0, 1);
  sim.drop = true;
  drive(-1, 0);
  assert(state.failed && !sim.marker);
  sim.drop = false;
  drive(0, 1);
  sim.stuck = true;
  drive(-2, 0);
  assert(state.recovery && sim.marker);
  sim.stuck = false;
  drive(-1, 0);
  assert(!state.recovery && !sim.marker);
  drive(0, 1);
  sim.cancel = true;
  drive(-1, 0);
  assert(!state.owned && !sim.marker);
  state = (mfc_Session){.owned = true, .recovery = true};
  sim.marker = true;
  drive(-1, 0);
  assert(!sim.marker && !state.owned);
  puts(
      "Simulated firmware passed all five modes, marker, unlock, dropout, "
      "cancellation, timeout "
      "and restart recovery");
}
