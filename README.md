<p align="center">
  <img src="docs/card.png" width="520" alt="lidcordion">
</p>

<p align="center">
  <img src="docs/demo.gif" width="360" alt="playing lidcordion">
</p>

# lidcordion

your macbook has a hidden lid angle sensor. lidcordion turns it into an accordion.

the lid is the bellows and the keyboard is the keys. sound only comes out while the lid is moving, and the faster you pump it, the louder it plays, just like a real accordion.

## how it works

- reads the built-in lid angle sensor straight from the mac's motion chip, in real time
- turns how fast the lid is opening or closing into air pressure for the bellows
- maps the keyboard to accordion notes and chords, played through real recorded accordion samples
- native swift app, no extra hardware

## run it

you need a macbook with a lid angle sensor (most recent macbook pros and airs; built and tested on an m3 pro), macOS 14 or newer, and xcode or the command line tools.

```bash
git clone https://github.com/nithinaru/lidcordion
cd lidcordion
./run.sh
```

it builds in release mode and opens fullscreen. if it says it can't find the sensor, press `return` to look again. some macs just don't have one.

## play it

hold the laptop sideways like an accordion. one hand pumps the lid, the other plays.

**solo layout (default)**

| keys | plays |
|---|---|
| `F G H J K L ; '` | C D E F G A B C |
| `T Y I O P` | the sharps |
| `C V B N M ,` | F, C, G, Dm, Am, Em chords (they stay on until the next one) |
| hold `shift` + a chord | adds the 7th |

**try this:** tap `V` for a C chord, then play `H H J K K J H G F F G H H G G` while you pump the lid. that's ode to joy.

**tip:** keep the lid above about 45°. close it much further and the screen can go to sleep mid-song.

**more layouts** (press `tab` to cycle)

| layout | what it's for |
|---|---|
| solo | one hand pumps, the other plays melody and chords. the default |
| duet | a friend pumps and you play with both hands. left side is a real accordion bass grid: `Z X C V` counterbass, `A S D F G` bass notes, `W E R T Y` major chords, `3 4 5 6 7` minor chords. right side is button-accordion treble |
| buttons | solo, but the notes are rows of buttons like a button accordion |
| c minor | solo keys with chords for minor tunes: `V` Cm, `C` Fm, `B` G, `N` Dm, `M` D♯, `,` A♯. added by [@guoriyue](https://github.com/guoriyue) |

**other keys**

| key | does |
|---|---|
| `tab` | switch layout |
| `↑` `↓` | octave up / down |
| `\` | change register (the accordion's tone switches) |
| `space` | let go of the held chord |
| `` ` `` | show the raw lid angle |
| `F1` | film mode: big lid angle and air readout for recording demos (on most macs it's `fn` + `F1`) |
| `return` | look for the sensor again |
| `esc` | leave fullscreen |

## remix it

the lid sensor can do a lot more than music. `LidSensor.swift` is about 40 lines and gives you the lid angle in degrees, so fork it and make your own thing. if you build something, send it to me.

## credits

reading the lid sensor comes from [LidAngleSensor](https://github.com/samhenrigold/LidAngleSensor) by sam henri gold, who figured out how to read it.

accordion samples: hohner button accordion recorded by jeff stauffer, sound bank by michael02022 with piotr barz for the [freepats](https://github.com/freepats/button-accordion-HN) project, cc0 / public domain.

## about me

i'm nithin, 18. i build weird, fun things with ai and hardware and post them on x: [x.com/nithinaru](https://x.com/nithinaru)

## license

code is MIT. samples are CC0.
