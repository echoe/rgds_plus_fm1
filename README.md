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

## Notes on running:

### Screens

If it's on the wrong screen, either add or remove the line 

export FM1_DISPLAY=1

from the script.

### Menu

-L1/R1 scroll by large amounts in the menu - you don't need to press down one million times.

-Pressing select lets you see your downloaded firmware. If you have a .fwsc you want to run put it in the /firmware/ folder and press select, you can run it from there.

-I've found that setting MHZ to 100 is a pretty decent guess for most firmware.

-Picking a firmware downloads and starts it.

### Using the virtual FM1

Touch controls are what I use. Press Select + Start at the same time to return to the menu.

There are also gamepad controls now. They're a bit weird, basically just emulating a mouse, but technically should work:

D-pad or left stick: Move the pointer, faster the longer you hold

A:	Press what's under the pointer. Hold it and move to drag or slide across keys

L1 / R1:	Turn the knob under the pointer

Y:	PLAY

Select + L1 / R1:	Slower or faster clock (restarts the firmware)
