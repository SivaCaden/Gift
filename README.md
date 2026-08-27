# Generative Studies

An asset-free Odin + raylib gallery containing three interactive generative
pieces:

- **Life in Bloom:** Conway's Game of Life, with living cells colored by age.
- **Boids: Time in Flight:** 7,000 birds driven by separation, alignment, and
  cohesion, using a uniform 3D spatial grid for neighbor searches.
- **Order in Chaos:** live Lorenz, Rossler, and Aizawa strange attractors drawn
  as evolving three-dimensional trajectories.

## Run

```sh
odin run . -o:speed
```

The speed optimization flag is required for the 7,000-bird simulation; an
unoptimized development build is substantially slower.

## Build

Install Odin and ensure `odin` is available on your `PATH`. The project uses
the raylib package bundled with Odin and does not require separate assets.

Odin cannot currently link Windows or Linux executables from macOS, so build
those packages on their native platform or use the release workflow.

### macOS

Build for the current Mac architecture:

```sh
odin build . -o:speed -out:GenerativeStudies
./GenerativeStudies
```

To create one universal binary for Apple Silicon and Intel Macs:

```sh
odin build . -o:speed -target:darwin_arm64 -out:GenerativeStudies-arm64
odin build . -o:speed -target:darwin_amd64 -out:GenerativeStudies-x86_64
lipo -create GenerativeStudies-arm64 GenerativeStudies-x86_64 \
  -output GenerativeStudies
```

### Windows

From PowerShell or Command Prompt on a Windows x86-64 machine:

```powershell
odin build . -o:speed -out:GenerativeStudies.exe
.\GenerativeStudies.exe
```

### Linux

Install the X11 and OpenGL development libraries on Ubuntu or Debian:

```sh
sudo apt-get update
sudo apt-get install --yes xorg-dev libgl1-mesa-dev
```

Then build and run the x86-64 executable:

```sh
odin build . -o:speed -out:GenerativeStudies
./GenerativeStudies
```

## Releases

Pushing a version tag builds native packages for Windows x86-64, Linux x86-64,
and universal macOS, then publishes them to a GitHub Release:

```sh
git tag v1.0.0
git push origin v1.0.0
```

The release workflow can also be run manually from the Actions tab to produce
downloadable workflow artifacts without publishing a release.

## Gallery

Click a study on the home screen. Use `H` or the on-screen `Home` button
to return.

## Life in Bloom

- Drag to plant cells; right-drag to prune them.
- `Space` pauses or resumes the garden.
- `S` advances one generation.
- `R` plants a new symmetrical garden; `C` clears it.
- `Up` and `Down` change the evolution speed.

## Boids: Time in Flight

- Drag to orbit the camera and scroll to zoom.
- `Space` pauses or resumes the flock.
- `R` releases a newly randomized flock.

## Order in Chaos

- Drag to orbit the camera and scroll to zoom.
- `1`, `2`, and `3` select the Lorenz, Rossler, and Aizawa attractors.
- `Space` pauses the trajectories; `R` restarts the current attractor.

If the linker reports that `libraylib.a` is ASCII text, the Odin checkout is
missing its Git LFS objects. Install Git LFS, then run:

```sh
git -C "$(odin root)" lfs pull
```
