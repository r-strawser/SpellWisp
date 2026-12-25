# SpellWisp

<img src="media/logo.png" alt="SpellWisp" width="160">

An addon for World of Warcraft Forever. A wisp rests in the middle of the gamepad crossbar and flies to the slot of each spell you cast.

## Themes

**Light** (default)

![The light theme](media/light.gif)

**Ember**

![The ember theme](media/ember.gif)

**Spirit**

![The spirit theme](media/spirit.gif)

## Features

- A spell with a cast time is one lap around its slot, exactly as long as the cast. Pushback, interrupts and channels show.
- Takes the color of the spell: fire, frost, lightning, shadow, arcane and nature (English spell names).
- Follows the crossbar layer in use (base, LT, RT, LT + RT).
- Bigger effect for big spells (60 second cooldown or longer, or a cast of 4 seconds or longer).
- Three themes (light, ember, spirit) and five ways of moving.
- Visual only: it never delays a cast and works in combat.
- Works with [Paddle Pages](https://github.com/r-strawser/PaddlePages) if you have it, but does not need it.

## Install

Copy the `SpellWisp` folder into `World of Warcraft\_forever_\Interface\AddOns` and restart the game.

## Commands

| Command | What it does |
| --- | --- |
| `/wisp` | List the commands and show the current settings |
| `/wisp demo` | Watch it play by itself |
| `/wisp theme [name]` | Switch theme: light, ember, spirit |
| `/wisp 1-5` or `next` | Motion: dart, glide, orbit, comet, blink |
| `/wisp speed 0.05-0.6` | Travel time in seconds |
| `/wisp size 0.5-2.5` | Size |
| `/wisp color` | Spell colors on or off |
| `/wisp follow` | Follow the page in use, on or off |
| `/wisp on\|off` | Show or hide the wisp |
| `/wisp diag` | Show what it can read of the crossbar |

## Known limits

- Gamepad crossbar only. Mouse and keyboard action bars are not supported.
- Spell colors go by the spell's English name. In other languages the theme's color is used.

## License

[MIT](LICENSE)
