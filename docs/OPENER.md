# Bringing the iPhone app to the front

iOS starts an app only when the person taps it, or when a paired computer with developer tools asks for it. Nod does not contain such a tool, but it can use one that you have, for example a script around [pymobiledevice3](https://github.com/doronz88/pymobiledevice3).

```sh
nod settings opener "/path/to/tool"
nod settings opener ""                 # without one
```

For each request, Nod runs `TOOL apps open com.bigbahar.nod --hold --json` (the last part of the name comes from `nod settings phone-app`), with `sh`, so the setting can also be `ssh otherbox tool`. The tool

- opens the app, and prints one JSON object in a line of its own: `{"opened": "com.bigbahar.nod", "already": false, "from": "com.apple.mobilesafari"}`. `already` is true when the app was in front, and `from` is the app that was in front before, or null;
- prints `{"woken": true}` when the iPhone is locked and the app was only started in the background. The app then makes the iPhone vibrate. The tool keeps trying to open it until the iPhone is unlocked;
- reads lines from its input: `wake` means start the app in the background once more, `back NAME` means bring that app to the front again;
- ends when its input ends.

If the tool ends early, Nod starts it again after two seconds. Without a tool, you open the app yourself.
