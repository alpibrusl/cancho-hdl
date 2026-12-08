"""Record every change of the stop design's power output (Pi 5 GPIO 24) with the kernel's event time. Test code only."""
import gpiod, sys, time, glob
from gpiod.line import Direction, Edge, Bias
chip = [p for p in sorted(glob.glob("/dev/gpiochip*")) if "rp1" in gpiod.Chip(p).get_info().label][-1]
req = gpiod.request_lines(chip, consumer="power-watch", config={24: gpiod.LineSettings(direction=Direction.INPUT, edge_detection=Edge.BOTH, bias=Bias.PULL_DOWN)})
out = open(sys.argv[1], "a", buffering=1)
out.write("start %.3f wall %s level %d\n" % (time.monotonic(), time.strftime("%H:%M:%S"), 1 if req.get_value(24).value else 0))
while True:
    if req.wait_edge_events(1.0):
        for e in req.read_edge_events():
            out.write("%.6f %s %s\n" % (e.timestamp_ns / 1e9, "on" if e.event_type == e.Type.RISING_EDGE else "off", time.strftime("%H:%M:%S")))
