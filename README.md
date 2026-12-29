## Credits:

- Thanks, fm1-emu project. This script/repo just repackages that emulator for portmaster and dual screens with a few speed tweaks.

## To use:

- Unzip the file
- Put the fm1emu directory and FM1Emulator.sh into your handheld's /ports/ folder.

### Using downloaded firmware

- Copy the firmware files into /ports/fm1emu/firmware/ . They will show up in the DOWNLOADED section.

### Script commands to fix issues in FM1Emulator.sh

Screen issues? Toggle:

export FM1_DISPLAY=1

If A and B are different toggle this option:

export FM1_SWAP_AB=1

You can also put this into a settings.txt within the /fm1emu/ folder. ... I think.

### Navigating the Menu

- L1/R1 scroll by large amounts in the menu - you don't need to press down one million times.
- Pressing select lets you see your downloaded firmware. If you have a .fwsc you want to run put it in the /firmware/ folder and press select, you can run it from there.
- I've found that setting MHZ to 100 is a pretty decent guess for most firmware. Set the MHZ by pressing the dpad left or right. By default the program does a little check and runs it at whatever MHZ 'seems' right from the first second or two of running the firmware.
- Picking a firmware downloads and starts it.

### Using the virtual FM1

Use the touchscreen, which supports multiple fingers!

Otherwise, there are gamepad controls using a pointer:

D-pad or left stick: Move the pointer, faster the longer you hold

A:	Press what's under the pointer. Hold it and move to drag or slide across keys

L1 / R1:	Turn the knob under the pointer

Y:	PLAY

Select + L1 / R1:	Slower or faster clock (restarts the firmware)

Select + Start: Go back to the menu

## To build:

- Download any fm1 firmware and put it in the same folder as this repo. This is so the script can test the firmware for speedups
- Run the script

That will create a download fm1emu_portmaster.zip that you can install as per the beginning of this README.

### Benchmarking and profiling

This is basically only useful to try and speed up additional parts of the emulation.

#### Profiler

- make_fm1_profiler.sh makes the profiler to find more things that the script can theoretically fix. Also the benchmark helps document any issues firmware has.
- It automatically picks the first firmware alphabetically in your firmware folder and profiles that.

#### Benchmarker

- This is built into the normal script, just download FM1_Benchmark and run it on device. It benchmarks the first firmware alphabetically at different mhz and logs the results.

## What firmware runs well on this weak chip with the speedups? A non-exhaustive list:

- AFFINE
- AMB-1
- ambpond
- Amenity
- Autojam FM-1
- Aurora
- Chiptrack (but I don't know how to use this, YMMV)
- Gio
- Orbita
- Pocket
- Samsara
- VNL-1
- Wirfahrn
- Zen-1
- Zenith

#### Firmware that doesn't 100% run but it works for me, your mileage may vary 

- Abyss
- Aisling
- Alter
- Amperbeats
- Argo
- Estela
- HYP-1
- Sill

#### Firmware that partially run (with stutters, but it can be doable depending on what exactly you want from it/if you can somehow turn off some of the usage)

- Aftab (the sun)
- Andromeda
- Makohai
- Nachtfahrt
- PaperLagoon
- Somewhere Else

#### Firmware that don't really run (with big stutters)

- Aether-FM1
- After Images
- Amass-20
- DUB-1
- DARK-1
- FM1-Dark
- Mutable Dreams
- Perf-1
- Shrub
- Tessera

## Changelog
- 0.2.0 - actual loading screen fix and also dual screen looks much more native
- 0.1.2 - more explicit portmaster support, photo in menu
- 0.1.1 - loading speed fix for menu
- 0.1.0 - gamepad controls
- 0.0.2 - attempt to use second core differently in emulation. this failed and was reverted
- 0.0.1 - first build, proving it actually does work
