"""Bench of the stop design (cancho-hdl DESIGN=stop) from a Pi 5: GPIO 23 is the kick, GPIO 24 reads power back.
Test code only. Times are the kernel line-event times for power and time.monotonic_ns() around the write for the kick."""
import gpiod, time, sys, glob
from gpiod.line import Direction, Value, Edge, Bias
chip = None
for p in sorted(glob.glob("/dev/gpiochip*")):
    with gpiod.Chip(p) as c:
        if "rp1" in c.get_info().label and c.get_info().num_lines >= 28: chip = p
print("chip", chip)
req = gpiod.request_lines(chip, consumer="stop-bench", config={
    23: gpiod.LineSettings(direction=Direction.OUTPUT, output_value=Value.INACTIVE),
    24: gpiod.LineSettings(direction=Direction.INPUT, edge_detection=Edge.BOTH, bias=Bias.PULL_DOWN)})
level = 0; last_kick = 0; passed = 0; failed = 0
def kick():
    global level, last_kick
    level ^= 1
    req.set_value(23, Value.ACTIVE if level else Value.INACTIVE)
    last_kick = time.monotonic_ns()
def edges(n, gap_ms):
    for _ in range(n):
        t = last_kick + gap_ms * 1_000_000
        while time.monotonic_ns() < t: pass
        kick()
def power(): return 1 if req.get_value(24) == Value.ACTIVE else 0
def drain():
    out = []
    while req.wait_edge_events(0):
        for e in req.read_edge_events(): out.append((e.timestamp_ns, 1 if e.event_type == e.Type.RISING_EDGE else 0))
    return out
def want(what, got, exp):
    global passed, failed
    ok = got == exp
    passed += ok; failed += (not ok)
    print(("ok   " if ok else "FAIL ") + what + ": " + str(got) + (" " if ok else " want " + str(exp)))
def quiet(ms): time.sleep(ms / 1000)
quiet(1200); drain(); last_kick = time.monotonic_ns()
want("a level that never changes: power", power(), 0)
edges(7, 50); quiet(5); want("seven edges in time: power", power(), 0)
edges(1, 50); t8 = last_kick; quiet(5); ev = drain()
want("the eighth: power", power(), 1)
if ev: print("     power rose %.3f ms after the eighth edge was written" % ((ev[-1][0] - t8) / 1e6))
edges(200, 50); want("200 more at 50 ms (10 s): power", power(), 1); want("  and no change of power in them", len(drain()), 0)
edges(100, 12); want("100 at 12 ms: power", power(), 1)
edges(30, 140); want("30 at 140 ms: power", power(), 1); want("  and no change of power in them", len(drain()), 0)
drops = []
for i in range(20):
    tl = last_kick; quiet(400); ev = drain()
    if len(ev) == 1 and ev[0][1] == 0: drops.append((ev[0][0] - tl) / 1e6)
    else: print("     run", i, "events", ev)
    edges(5, 50); quiet(5)
    if i == 0: want("kicked again at once after a trip: power", power(), 0)
    quiet(1100); drain(); last_kick = time.monotonic_ns() - 200_000_000
    edges(8, 50); quiet(5); drain()
    if power() != 1: print("     run", i, "did not come back on")
want("20 stops, each one drop of power", len(drops), 20)
if drops:
    drops.sort(); print("     drop after the last kick, ms: min %.3f median %.3f max %.3f" % (drops[0], drops[len(drops)//2], drops[-1]))
    want("  every drop between 149 and 152 ms", all(149 <= d <= 152 for d in drops), True)
want("on before the fast edge: power", power(), 1)
edges(1, 3); quiet(5); want("an edge 3 ms after another: power", power(), 0)
quiet(1100); drain(); last_kick = time.monotonic_ns()
edges(300, 2); quiet(5); want("300 edges 2 ms apart: power", power(), 0)
quiet(1100); last_kick = time.monotonic_ns()
edges(15, 300); quiet(5); want("15 edges 300 ms apart: power", power(), 0)
quiet(1100); last_kick = time.monotonic_ns() - 200_000_000
edges(8, 50); quiet(5); want("eight edges after a second of quiet: power", power(), 1)
quiet(400); want("left alone: power", power(), 0)
req.set_value(23, Value.INACTIVE); req.release()
print("RESULT: %d passed, %d failed" % (passed, failed))
