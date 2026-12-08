# What the FPGA is for, here: experiments on the Tang Nano 20K, in cancho first

Written 2026-10-29 on branch `hardware-test-tang-nano-20k`. What is measured is marked **measured**; everything else is a plan.

## What is on the table

* **The board** (measured): a Tang Nano 20K, Gowin GW2AR-18, attached over USB as a Sipeed "USB Debugger" (FT2232, `0403:6010`).
  Interface 0 is JTAG (`/dev/ttyUSB0`, programming only), interface 1 is the UART (`/dev/ttyUSB1`).
  The part has about 20k LUT4, 15.5k flip-flops, 46 block RAMs; the two designs here use under 2 % of it and close timing at
  about 175 to 185 MHz against the 27 MHz clock.
* **The flow** (measured): `chw generate --target systemverilog` writes the register block from a `.chw` contract; the
  hand-written UART/AXI4-Lite bridge in `rtl/` puts it behind a serial port; Yosys, nextpnr-himbaechel and `gowin_pack`
  (the OSS CAD Suite, `/home/alpibru/oss-cad`) build `top.fs`; `openFPGALoader -b tangnano20k` loads it to SRAM.
  Loading needs raw USB access (`sudo`, or a udev rule not yet written).
* **Both sides of the contract, on the real chip** (measured): `tests/hardware/board_replay.py` replays the behavioral
  corpus on the board and gets 25 of 25 equal to the reference model (resets emulated, reported).
* **The host side in native cancho** (measured): `boards/tang-nano-20k/host/probe.cho` opens `/dev/ttyUSB1` through the
  `Tty` capability, configures 115200 8N1, reads `CTRL` over the bridge and prints `00 00 00 00 00`.
  `cancho authority` says it performs `tty_open("/dev")`, `tty_read`, `tty_write`, `poll`, `io_write`, `heap` and
  "never touches ... foreign code". No `extern fn`, no Python.

## Results since the first write-up (2026-10-29, same day)

* **The compiler written in cancho** (measured). cancho at `471b8e93` has `scripts/build-standalone.sh`: the Rust `cancho` builds the
  command line written in cancho (stage 1), which builds itself (stage 2), which builds itself again (stage 3); stage 2 and stage 3
  are byte-identical (sha256 `ce39e42c...`). That binary (`--version`: `cancho 0.0.0 (rev 471b8e93...)`, 3.1 MB) then ran
  `host/probe.cho` against the board, and built `chw` from `scripts/build.sh` whose `generate` output is byte-identical to the older
  `chw` for the two contracts and two targets compared (`leds.chw` and `uart.chw`; SystemVerilog and C header). The repository's
  `.cancho-rev` still pins `7e4088b`; nothing here moved it.
* **An image filter on the board** (measured). `rtl/img_stream.v` is a streaming 3x3 filter (pass, invert, threshold, Sobel, box
  blur) behind the UART; `host/imgtest.cho` sends a 64x48 greyscale image in each mode, reads the answers while writing, and compares
  every byte with the same filter written in cancho: **5 modes x 3072 pixels, 0 different**. Whole run (compile included) 6.5 s. The
  design uses 809 LUT4, 238 flip-flops and 2 block RAMs and closes timing at 78 MHz against 27 MHz. The contact sheet
  (original, pass, invert, threshold, Sobel, blur) is `docs/img/tang-nano-20k-image-filter.png`. The Sobel and blur windows end at the
  current pixel, so those two outputs are the image shifted by one pixel down and right, and zero in the first two rows and columns;
  that is the stated definition, not a bug. This is a hand-written design, outside the `.chw` contract flow; the contract flow only
  covers register blocks.
  Not measured: any speed advantage. At 115200 baud the serial line is the limit (about 11.5 KB/s each way); a 64x48 image takes 0.27 s
  per direction, and the filter itself keeps up with the line.

* **BRAM test** (measured). `rtl/mem_test.v` is an 8192-byte RAM with a built-in self-test (five patterns) behind the UART;
  `host/memtest.cho` runs it from cancho: the board's self-test reports 0 differing bytes in all five patterns; the host reads 64
  addresses back after the self-test fill (0 different, so the fill really wrote); the host writes 2048 pseudo-random bytes at
  distinct addresses and reads them all back (0 different). 4 block RAMs, 425 LUT4, 148 MHz. Yosys prints 6 warnings from its
  block-RAM mapping (unused write-data bits set to undefined); the build still completes and the test passes, but the warning gate of
  `check.sh` would refuse this design as it stands. The self-test judges itself; only the host steps are independent evidence.
* **The laptop webcam through the filter** (measured). ffmpeg grabs the LGE FHD camera (`/dev/video0`), scales to 96x72 greyscale,
  and `host/camfilter.cho` (cancho; reads frames on standard input, streams them through the board, writes frames on standard
  output) does the rest. 4 real frames x 5 modes = 27,648 pixels per mode, compared byte for byte with an independent Python
  implementation of the same definition: **0 different in every mode**. The camera is not a cancho capability (the `Tty` design says
  a camera `ioctl` is an open question), so ffmpeg is the helper here, as the robot's camera stack would be.
  Speed, not tuned: 2.6 s per 96x72 frame, because `camfilter` writes 16 bytes per poll; the serial line itself would allow about
  0.6 s per frame. No camera frame is kept in the repository.

* **Line rate of the camera path** (measured). `camfilter` now keeps at most 48 bytes in flight, using the board's one answer per byte
  as credit: 0.87 s per 96x72 frame (was 2.6 s), output byte-identical to the verified one. The limit is the USB serial adapter: with
  96 or more bytes in flight it silently loses data (`tests/hardware/adapter_window.py`: 64 and below clean, 96 and 128 lose most of a
  3000-byte stream). The image design also got a 256-byte result FIFO, because the host sends back to back and the transmitter
  restarts a few clocks late after each byte (a 1600-byte back-to-back stream in simulation: 0 lost). A live pipe, ffmpeg at 1 frame/s
  into `camfilter` into a reader: 6 frames out at the camera's rate (first at 3.6 s, camera start-up included).
* **E4, the deadman** (measured, on the board). `deadman.chw` (CTRL.ENABLE, TIMEOUT_MS, KICK.SEQ; `chw check` clean) and the
  hand-written `rtl/deadman.v` behind it: armed, a change of KICK.SEQ restarts a millisecond counter; when it reaches TIMEOUT_MS the
  trip latches and `torque_ok` drops (LED 0 lit while ok, LED 1 while tripped); only ENABLE=0 clears it; TIMEOUT_MS=0 never trips.
  `host/deadman.cho` checks from cancho, against the board's own clock: disarmed at start; armed reads ok; 24 kicks 50 ms apart,
  24 of 24 polls ok; after the last kick the trip is first seen **197 to 210 ms** later (8 runs, 200 ms timeout; the clock starts a few
  ms before the host sees the acknowledgement, so a value just under 200 is expected); a kick after the trip changes nothing;
  ENABLE 0 then 1 re-arms; a 500 ms silence with TIMEOUT_MS=0 stays ok. 700 LUT4, 152 MHz, no Yosys warning.
  Update (cancho-hdl#21): the trip is now read through a contract register, `STATUS` (RO, volatile, 0x0C), because the generator gives
  device-written registers an input (`reg_status_in`); the `T` command of the first version is gone from the bridge, and the board test
  passes the same way (trip seen 204 ms after the last kick, 3 runs). Limits, stated: the "output" is an LED, nothing has been connected
  to a servo or a scope; the timing figure is the host's view through a USB serial link, good to a few milliseconds, not a
  measurement of the hardware's accuracy.

* **The lab design: analyzer, sequencer, histogram** (measured, on the board; `lab/lab.chw`, `rtl/lab.v`, `host/labio.cho`,
  `host/lab_test.cho`; 3515 LUT4, 8 block RAMs, 98 MHz; `check.sh` simulates it, 12 checks). Registers read from the instruments
  go through the new device-written inputs (cancho-hdl#21).
  1. Histogram (4096 bins x 16 bits): 2000 pseudo-random shots over 16 outcomes, every bin equal to the host's own count, total 2000.
     The same engine counted `qsim sample` output for two circuits (GHZ 3 qubits, 1000 shots; 5 qubits in uniform superposition, 4000
     shots): all bins equal to qsim's counts. **This found a real bug**: the first version never cleared bin 0 (the clear loop's write
     enable lagged its address by one clock), 981 counts left over after a clear; the simulation had not caught it because bin 0 was
     never non-zero before a clear. The simulation now checks it and fails on the old RTL.
  2. Sequencer watched by the analyzer on the same 27 MHz clock: four events programmed 135,000, 27,000 and 13,500,000 ticks apart;
     recorded spacing differs from programmed by **0 ticks** (all three). Same clock, so this shows the two instruments agree, not
     that either is right against an outside reference.
  3. Analyzer on the UART line: 87 edges recorded; the one-bit interval is **234.30 ticks** (115200 baud would be 234.375, so the
     adapter runs about 0.03 % fast); six bytes the host sent 50 ms apart (host sleep of 50 ms) are stamped 1,351,772 to 1,358,363
     ticks apart, that is 50.07 to 50.31 ms by the FPGA's clock.

* **Streaming least squares, a numerical example** (measured, on the board; `stats/stats.chw`, `rtl/stats.v`, `host/stats_test.cho`;
  3 of 48 18x18 multipliers, 80 MHz, no Yosys warning). 2048 points (x, y) are streamed; the board accumulates n, Sx, Sy, Sxx, Sxy, Syy
  in exact integers (48- and 64-bit). The host (cancho) compares: (1) each sum with the same sums computed in integers: **0 different**;
  (2) the line from the board's sums (normal equations, in floats) with `std.linalg.lstsq` (Householder) on the same points: slope
  0.429102290 and intercept 99.961410 from both, difference below the printed resolution (1e-15 for the slope, 1e-12 for the intercept);
  R squared 0.947992. This is the "exact integer accumulators" case of the stats discussion: the board never rounds, the one rounding is
  in the host's division. Limits: the data are synthetic and the points arrive over a 115200 baud link (13 s for 2048 points, one 10-byte
  write each), so there is no speed claim; x is 16-bit and y 15-bit signed.

* **8-bit matrix-vector product, and what 8-bit costs** (measured, on the board; `gemv/gemv.chw`, `rtl/gemv.v`, `host/gemv_test.cho`;
  2219 LUT4, 1 block RAM, 91 MHz, no Yosys warning). A 32 x 32 signed 8-bit matrix and vector are loaded over the UART (about 5 s for the
  1024 weights), one multiply-accumulate every 3 clocks, exact 32-bit sums. **A. exact:** 32 of 32 rows equal both the integer product
  computed in cancho and `std.linalg.gemv` on floats. **B. quantisation:** a matrix and vector of reals are rounded to 8 bits (scale 127),
  multiplied on the board, divided by 127 x 127 and compared with `std.linalg.gemv` on the unrounded reals: largest difference 0.0143 for
  results up to 8.23 (0.17 %), against a worst-case bound of 32/127 = 0.252; this is the cost of 8-bit weights, not an error of the
  board. This is the "int8 inference with an accuracy study" case of the ml discussion at its smallest: one layer, no activation, the data
  synthetic, not a cancho-ml model (I have not read cancho-ml). No speed claim: the link is the limit.

* **A table query: GROUP BY with a filter** (measured, on the board; `table/table.chw`, `rtl/table_agg.v`, `host/table_test.cho`). The
  board answers `SELECT key, COUNT(*), SUM(v), MIN(v), MAX(v) FROM rows WHERE v >= :min GROUP BY key` for rows (8-bit key, signed 16-bit
  value) streamed in; the sum is 48-bit signed. cancho streamed 1500 rows twice, with `v >= -200` (919 rows kept) and `v >= 500` (382
  kept), and read back 12 groups x (count, sum, min, max) plus the two row counts: **0 figures different** from the same query computed
  in cancho, in both queries. The design uses 256-entry memories, runs at 129 MHz by nextpnr, and the simulation checks 13 things
  including an empty group and a clear. nextpnr first reported hold-time violations for this design (112 in the first run, all through the
  memory write-enable, which was `we | clearing`). Fixed by putting a register in front of every RAM pin (read address, write enable,
  write address, write data): 0 violations, 102 MHz, the simulation still passes 13 of 13 and the two queries on the board are still
  0 figures different. No speed claim: 1500 rows took about 10 s over the serial link.

* **A model fitted by cancho-ml, inferred on the board** (measured; `host/ml_infer.cho`, `tests/hardware/ml_export.py`, the matrix-vector
  design above with a 1 x 8 matrix). `ml` (built from cancho-ml at its head with `--ignore-compiler-rev`, compiler `471b8e93`; the repository
  pins `0207556`) fitted `--model linear` on 100 synthetic rows (8 features, y = w.x + 3 plus noise). The coefficients were recovered by
  asking `ml predict` for the zero row and the eight unit rows, not by reading the binary model file. cancho rounds weights and inputs to 8
  bits (scale 60), the board forms the exact integer dot product, and cancho divides by 3600 and adds the bias in full precision. Against
  `ml predict` on 20 held-out rows (predictions between -1.8 and 10.1): **mean difference 0.015, largest 0.039**. That is what 8-bit costs
  for this model, not an error of the board. Python is plumbing only (it runs `ml` and prints integers). Limits: a linear model is one
  dot product, so this is the smallest inference there is; the logistic, tree and boosting models of cancho-ml were not tried; the data are
  synthetic; one sample per round trip (about 0.2 s); nothing here is a speed claim.

* **A toy language model, its matrix products on the board** (measured; `tests/hardware/llm_train.py`, `llm/corpus.txt`, `llm/model.txt`,
  `host/llm_gen.cho`; the matrix-vector design extended to four matrices with one-write-per-weight and per-input registers, 91 MHz, 0 hold
  violations). This is **not a transformer and not a large model**: a character model with a 4-character context, 8-number embeddings and
  three bias-free 32 x 32 layers (about 3,300 parameters, 27 characters), trained by `llm_train.py` (numpy, manual gradients) on a 700-character
  paragraph, 90 % next-character accuracy on that same text in float and 89.5 % in the 8-bit integer pipeline. It memorises the paragraph and
  loops; nothing here is language ability. What was measured: cancho loads the three matrices (3072 weights, about 15 s), then for each
  character the board computes the three products (exact 32-bit sums) and the host does the embedding lookup, relu, rescale and argmax in
  integers. The same pipeline also runs on the host. Over 40 generated characters: **0 of 1,280 logits and 0 of 40 characters differ between
  the board and the host pipeline**; the text ("the " then "safety core it runs. a clear the safety ...") is also what the trainer's own
  integer pipeline produces. The float model's greedy text differs after a few characters (the 8-bit pipeline picks another branch), so
  position-by-position agreement with it is low (5 of 40) and is not a quality measure. Speed: 1.7 s a character, 90 s for the run, almost
  all of it register traffic over the 115200 baud link (about 300 register accesses a character); the multiply-accumulates take
  microseconds. This is as small as a "language model" gets, and it shows the pipeline, not a capability.

* **Faster serial, and block commands** (measured, on the board, 2026-10-30; `rtl/uart_axil_bridge.v`, `host/labio.cho`, `host/blocktest.cho`,
  `host/llm_gen.cho`; `build.sh` takes `CLKS=` for the UART speed). The bridge gained four commands that carry many words in one frame:
  `B`/`I` write n words to one address or to consecutive registers, `E`/`D` read them; one response byte at the end (0x02 if any word failed).
  The simulation checks 9 cases (21 of 21 in `top_tb.v`). Table query (1500 rows, WHERE v >= -200, the group-by design), wall time of the
  built program, every run **0 figures different** from the same query in cancho:

  | serial | row writes and result reads | wall time |
  |---|---|---|
  | 115,200 | one `W` per row, one `R` per result register | 10.8 s |
  | 115,200 | `B` frames of 60 rows, one `D` for the five results | 1.5 to 1.8 s |
  | 1,000,000 | one `W` / `R` each | 10.2 s |
  | 1,000,000 | `B` frames of 255 rows | 0.25 s |
  | 1,500,000 | `B` frames of 255 rows | 0.25 s |
  | 3,000,000 | `B` frames of 255 rows | **53 figures different** (the run also timed out after 126 s) |
  | 3,000,000 | `B` frames of 4 rows | 0 different, 2.4 s |
  | 3,000,000 | one `W` / `R` each | 0 different, 9.5 s |

  What this says: the single-write protocol is bound by one USB round trip per register (about 7 ms), so a faster baud rate alone
  changes almost nothing (10.8 s to 10.2 s); the block commands remove the round trips, and then the baud rate matters. At 1 and 1.5
  Mbaud a 1,020-byte frame arrived whole, so the loss seen earlier (about 64 bytes in flight, with the board answering every byte) did not
  recur for a long host-to-board write at these speeds; why it happened then is still not known. At 3 Mbaud long frames lose data and short ones do not; **the cause was not established** (the
  adapter, the host's serial driver, and the bridge or the register block at 9 clocks a bit are all possible). The toy language model
  (the gemv design built for 1,000,000 baud), 40 characters, 0 of 1,280 logits and 0 of 40 characters different from the host pipeline in
  both runs: 89.7 s with single writes, **49.3 s** with the weights in 64-word frames and each input vector in one frame. What is left
  is the result readout, 64 single register accesses per layer (select a row, read it), because that design has no auto-increment read;
  fixing that is a design change, not a protocol one. Hazard, stated: a block frame that the host does not finish leaves the bridge
  waiting for it and the following commands go unanswered until the board is reloaded (a first toy-model run hung that way after the
  wrong bitstream was loaded). `build.sh` also gained `ALLOW_WARN=1`, because Yosys' block-RAM mapping of the gemv and mem designs
  prints harmless "select out of bounds" warnings that the script otherwise treats as a failure.

## Where it meets cancho-robot

cancho-robot exists to answer one question: can the compiler prove the *only* thing able to move the arms is the safety core.
The compiler can prove it about the controller's code. It cannot prove it about the computer that code runs on, the USB-serial
adapter, or a second process on the Pi. An FPGA between the controller and the servo bus moves part of the claim into
hardware the contract describes:

1. **Hardware deadman and limit gate (best fit).** The FPGA owns the only wire to the Feetech bus. Registers, declared in a
   `.chw`: `TIMEOUT_MS`, `KICK`, `TORQUE_ENABLE`, per-joint `LIMIT_MIN`/`LIMIT_MAX`, `SPEED_MAX`. If the controller stops kicking,
   the gate drops torque. A goal-position write outside the limits never reaches the bus. The same contract gives cancho a
   binding (`gen_binding`) and the C header and device tree for free, and `chw diff`/`impact` say what a limit change invalidates.
2. **Bus recorder.** Timestamped capture of every packet in both directions at the FPGA's clock, a cycle-accurate ground truth for the
   0.33 ms median servo latency that lex-robot measured in software, and for what the controller really sent.
3. **Deterministic sync write / two-arm fan-out.** One command from the controller, both arms updated on the same clock edge.
4. **Offloaded checks** (kinematics bound, collision capsule test in fixed point) are possible but the weakest fit: the
   safety core is small, and the gate in (1) is what turns a software claim into a hardware one.

## Experiments, in order

| # | What | Needs | Status |
|---|---|---|---|
| E1 | cancho talks to the board through `Tty` | board | **done** (`host/probe.cho`) |
| E2 | A cancho CLI `fpga` (`r ADDR`, `w ADDR DATA`, `selftest`) and the corpus replay in cancho, so Python is gone from the loop | E1 | next |
| E3 | Round-trip latency and throughput of the bridge from cancho, 1000 transactions; find the baud limit (115200 up to 3 Mbaud on the FT2232) | E2 | |
| E4 | `deadman.chw`: `TIMEOUT_MS`, `KICK`, an output; test in simulation, then on the board: kick stops, output drops within the declared time | E2 | **done**, LED as the output, no scope (see results) |
| E5 | Feetech passthrough with a recorder: a second UART at 1 Mbaud between a servo adapter and the bridge; first with a loopback, then a real servo, read-only (ping) | servo + adapter, an operator present | |
| E6 | The limit gate in front of goal-position writes; only after E5 has run read-only | E4, E5, the e-stop | |

Rules carried over from the robot repo: read before write, an operator at the e-stop for anything that moves.

## What this does not claim

Nothing here has moved a servo. The designs are in SRAM, so a power cycle erases them. The UART bridge is hand-written and not
part of the product. Reset on the board is emulated by writing reset values back. A guarantee for the board needs a line in
`docs/guarantees.md`, written only after the experiment behind it has run.

## Bus tap: listening to a servo bus (DESIGN=tap)

`DESIGN=tap` is the lab design (analyzer, sequencer, histogram: `lab/lab.chw`) with the analyzer's probe moved off the UART's RX pin to a
separate input, `tap`, **header pin 76** (IOT30B, bank 1, 3.3 V; third pin of the right-hand header, next to GND; the 5 V pin is the
first one of that row). Two flops synchronise it, so every edge is recorded two ticks late, the same for all of them. The FPGA only
listens: `tap` is an input with a weak pull-up, so an unconnected tap reads idle high, like the bus.

* **3.3 V only.** A 5 V bus goes through a level shifter (or a divider) first; the voltage of the bus is measured, not assumed.
* Build: `DESIGN=tap CHW=./chw sh boards/tang-nano-20k/build.sh /tmp/tap-build`; load with `openFPGALoader -b tangnano20k top.fs`.
* Bench without hardware: `tb/tap_tb.v` (run by `check.sh`) drives a ping and its reply at 1 Mbaud on `tap`, drains the analyzer over the UART,
  decodes the bytes from the recorded edges and checks the turn-around in ticks. Pointing the probe back at the UART pin fails it.
* Board, nothing wired: `tests/hardware/tap_idle.py` arms the analyzer and expects one entry, high (measured 2026-11-03: 1 entry, level 1, 3 s).
* The FIFO holds 512 edges (about 25 short packets); drain it while disabled. Because the probe is no longer the UART, draining is not recorded.

## The deadman by one wire (DESIGN=stop)

Written 2026-12-08. For cancho-os `docs/training.md`, slice T2: a stop that does not depend on a host's serial port, its USB stack or a
register write. `rtl/stop.v`, `rtl/top_stop.v`, `tang_nano_20k_stop.cst`; the bench is `tb/stop_tb.v`, run by `check.sh`.

* **What it does.** One input, `kick` (header pin 76, pulled down), which a controller toggles while its loop is alive. One output,
  `power` (header pin 80), meant to hold a switch in a motor supply closed. Power comes on after eight edges in a row, each 10 to 150 ms
  after the one before. It drops when 150 ms pass with no edge, or when an edge comes sooner than 10 ms after another (a loop that spins,
  or noise), and stays off until the wire has been still for a second.
* **In simulation**: 21 checks pass; five mutants of `stop.v` (each bound of the window, the count of eight, the second of quiet) each fail
  the bench. Yosys `synth_gowin` gives no warning; nextpnr reports 191 MHz against the 27 asked.
* **On the board (measured, 2026-12-08)**: loaded into the FPGA's memory, not its flash. A Raspberry Pi 5 kicked it from GPIO 23 and read
  `power` back on GPIO 24 (`tests/hardware/stop_bench.py`, libgpiod, with the Pi building a compiler at the same time): 17 checks of
  17. Power rose 0.005 ms after the eighth edge was written. In 20 stops, power dropped **150.009 to 150.014 ms** after the last kick
  (median 150.011). 200 kicks at 50 ms, 100 at 12 ms and 30 at 140 ms never dropped it; an edge 3 ms after another did; 300 edges 2 ms
  apart and 15 edges 300 ms apart never turned it on.
* **Seen before the design was loaded**: both pins read high on the Pi, against the Pi's own pull-downs. Whatever the board holds at
  power-on (its flash was not read) pulls or drives pin 80 high, so **a board that has just been powered would close the switch**
  until this design is in its flash. How strongly it pulls is not measured: the driver's own pull-down must be shown, on the bench, to
  win against it, or the design written to flash before a switch is ever wired.

Not claimed: anything with a switch, a driver or a supply on pin 80 (it has driven one input of a Pi); that pin 80's bank is right for
any driver but a 3.3 V input; the times as a scope would see them (they are the Pi's line-event times); the design in flash.

### The stop kicked by a real kernel: the window widened to 2 s (2026-12-08, later)

A Raspberry Pi 4 running cancho-os (its branch `arm-kick`, `docs/kick.md`) kicked pin 76 from its header pin 16; a Pi 5 recorded pin 80
(`tests/hardware/stop_power_watch.py`). **Measured:**

* With the first window (10 to 150 ms) and a kernel that kicks every 40 ms: power 285 ms after the kernel was asked, and held through
  20 s of an idle console. Of fifteen ordinary console lines, **seven tripped it** (long serial output, reads of the SD card, servos
  that do not answer): a kernel that polls and has no interrupts holds its one loop longer than 150 ms in honest work.
* So `top_stop.v` now builds the board's design with **10 ms to 2 s, and 3 s of quiet after a trip**; `stop.v`'s own defaults, which the
  bench uses, are the first ones (21 checks, unchanged). The kernel kicks every 250 ms.
* With that: power 1.95 s after it was asked for; fourteen of the fifteen lines held; 45 s idle with no change; power gone 1.93 s after
  the kernel gave it up, and **1.87 s after the kernel was made to crash**, the board coming back with its pin an input and no power.

Not claimed: `stop_bench.py`'s numbers for this window (it was run for the first one only, and its times assume 150 ms); a scope; a
switch; more than one run of each line.

**In the flash since 2026-12-08** (the owner's yes): `openFPGALoader -b tangnano20k -f` of the 2 s build, from the Pi 5.
Pin 80 read low against the Pi 5's pull-down before and after. Not done: the board's power taken away and given back
with pin 80 watched through it, which is what a switch would see.
