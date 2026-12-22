# lid

Keep a Mac awake with the lid closed, so your agents, builds and downloads keep running.

`caffeinate` doesn't help here: closing the lid puts a Mac to sleep in a different way. `lid` turns that sleep off, and gives it back before the battery runs out.

```
lid on          stay awake with the lid closed (on AC, or on battery above 20%)
lid off         sleep on lid close as usual
lid             show the mode and what the guard did last
lid log [N]     last N lines of the guard's log
lid install     install or update the guard (asks for your password)
lid uninstall   remove the guard and turn normal sleep back on
```

## Install

```sh
git clone https://github.com/artemiithefrog/lid.git ~/.config/lid
mkdir -p ~/.local/bin && ln -s ~/.config/lid/lid ~/.local/bin/lid   # any folder in your PATH
lid install
lid on
```

Plain shell, no dependencies. I use it on a MacBook Pro with macOS 27.

## How it works

`lid on` writes `on` to `~/.config/lid/desired`. A small root daemon, `lid-guard`, runs when that file changes and once a minute, then decides:

| Mode | Power | Result |
|---|---|---|
| on | charger | stays awake |
| on | battery above 20% | stays awake |
| on | battery at 20% or lower | sleep is back until you connect the charger |
| off | any | normal sleep |

- With the lid closed, the built-in display is turned off.
- With an external display connected, `lid` leaves the screen alone. That is Apple's own closed-lid mode.
- If the battery level can't be read, sleep comes back.
- The daemon runs a root-owned copy in `/usr/local/libexec`, never the file in your home folder.

Sleep is switched with `pmset -a disablesleep`, which Apple doesn't document, so a macOS update could change it.

## Before you use it

- **Heat.** A Mac working inside a bag gets hot, and `lid` doesn't watch the temperature.
- While `lid on` is active, Sleep in the Apple menu does nothing. Run `lid off` first.
- To change the 20% limit, edit the number in `com.artemiithefrog.lid-guard.plist` and run `lid install`.

## Tests

```sh
sh test.sh
```

No root needed: the tests run the guard against fake `pmset` and `ioreg`.

## License

MIT
