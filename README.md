## To build:

-Download any amount of .fwsc firmware and put it in the same folder as this repo. this is so the script can test the firmware

-Run the script

-unzip the zip onto your rgds+

-pick firmware files to download and run them at the MHZ you pick

-profit?

### Benchmarking and profiling

This is basically only useful to try and speed up additional parts of the emulation.

-make_fm1_profiler.sh makes the profiler to find more things that the script can theoretically fix. Also the benchmark helps document any issues firmware has.

-It automatically picks the first firmware alphabetically in your firmware folder and profiles that.

## Script commands to fix issues

If it's on the wrong screen, swap

export FM1_DISPLAY=1

to 0. If the buttons are reversed for your device you can swap them with this line:

export FM1_SWAP_AB=1

You can also put this into a settings.txt within the /fm1emu/ folder. ... I think.

## Notes on running:

First load takes a while as it downloads the firmwarehub listing. Loads after this should load from cache and load faster, but it still does take a second to load up.

You can see an example screenshot of the menu in menu_view.png in this repository.

### Navigating the Menu

-L1/R1 scroll by large amounts in the menu - you don't need to press down one million times.

-Pressing select lets you see your downloaded firmware. If you have a .fwsc you want to run put it in the /firmware/ folder and press select, you can run it from there.

-I've found that setting MHZ to 100 is a pretty decent guess for most firmware. Set the MHZ by pressing the dpad left or right. By default the program does a little check and runs it at whatever MHZ 'seems' right from the first second or two of running the firmware.

-Picking a firmware downloads and starts it.

### Using the virtual FM1

Use the touchscreen! Otherwise, there are gamepad controls using a pointer:

D-pad or left stick: Move the pointer, faster the longer you hold

A:	Press what's under the pointer. Hold it and move to drag or slide across keys

L1 / R1:	Turn the knob under the pointer

Y:	PLAY

Select + L1 / R1:	Slower or faster clock (restarts the firmware)

Select + Start: Go back to the menu

### What firmware runs well on this weak chip with the speedups? A non-exhaustive list:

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
- Estela
- HYP-1
- Sill

#### Firmware that partially run (with stutters, but it can be doable depending on what exactly you want from it/if you can somehow turn off some of the usage)

- Aftab (the sun)
- Andromeda
- Argo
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
0.0.1 - first build, proving it actually does work
0.0.2 - attempt to use second core differently in emulation. this failed and was reverted
0.1.0 - gamepad controls
0.1.1 - loading speed fix for menu
