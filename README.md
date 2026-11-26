# mtrain

A piano trainer for Linux with a game-like feel, inspired by osu!.

Import a MIDI or MusicXML piece, plug in a MIDI keyboard and practise from the sheet music. Each hand can wait for
you, be judged while you play in time, or be played for you. Pick the bars you want to work on, get a grade after
each run and watch your accuracy and tempo improve over time. Click any symbol in the score to learn what it means.

## Build

You need Linux with X11. On Arch:

```sh
sudo pacman -S c3c gcc glfw fluidsynth alsa-lib fontconfig libx11 libxext soundfont-fluid
```

Then:

```sh
git clone https://github.com/Teero888/mtrain.git
cd mtrain
c3c build mtrain
./build/mtrain
```

mtrain is built with [C3](https://c3-lang.org/) 0.8.6.

## Licence

[AGPL-3.0-only](LICENSE). Bundled libraries and fonts keep their own licences.
