import GestureCore

enum Help {
    static let text = """
        gesture: trackpad gestures for the Mac, from the command line.

        A gesture is something fingers do on the trackpad, with the actions that run then. It works in
        every app, or only in one. The command line and the Gesture app change the same gestures, and
        changes work right away.

        GESTURES
          gesture list [--app <app>] [--json]     The gestures there are.
          gesture set <gesture> <actions> [options]
                                                  Puts actions on a gesture. If the same gesture is set
                                                  already, for the same app and held keys, this replaces it.
          gesture remove <gesture> [--app <app>] [--holding <keys>]
          gesture remove --all
          gesture on <gesture> | off <gesture>    Turns one on or off, keeping it. Takes --app and --holding.
          gesture pause | resume                  Turns all of them off and on.
          gesture gestures [--json]               Every gesture there can be, by its name.
          gesture actions [--json]                Every action there can be.

        ACTIONS, for set and run. Several run one after the other, in the order written.
          --shortcut "cmd+shift+4"     Presses a keyboard shortcut. Keys: letters, digits, f1 to f20, tab,
                                       return, space, delete, forward-delete, escape, left, right, up,
                                       down, home, end, pageup, pagedown. Modifiers: cmd, shift, opt, ctrl, fn.
          --window left-half           Moves, resizes or closes the window in front.
          --system mission-control     Controls the Mac: Mission Control, sound, playback, the Trash…
                                       empty-trash asks first, as Finder does.
          --click middle               left, right, middle or double.
          --open Safari                Opens an app (name or bundle identifier), a file or folder, or a URL.
          --type "text"                Types text.
          --shell "command"            Runs a command with zsh.
          --applescript "script"       Runs an AppleScript.
          --run-shortcut "name"        Runs a shortcut of the Shortcuts app.
          --wait 0.5                   Waits, in seconds, before the next action.
          --nothing                    Does nothing. With --app, it turns off a gesture in just that app.

        OPTIONS, for set
          --app <app>                  Only in this app: its name or bundle identifier.
          --holding cmd,shift          Only with exactly these keys held.
          --repeat [seconds]           Again and again while the fingers stay down, 0.2 seconds apart.
          --off                        Sets it, turned off.

        TRYING THINGS
          gesture perform <gesture>    Acts as if fingers did it now, in the app in front.
          gesture run <actions>        Runs actions now, without a gesture.
          gesture watch [--json]       Prints each gesture as it is done, until stopped with ctrl+c.

        BRINGING GESTURES IN AND OUT
          gesture import bettertouchtool [--file <preset>] [--replace] [--dry-run]
                                       The trackpad gestures of BetterTouchTool on this Mac, or of a
                                       preset exported from it.
          gesture import <file> [--replace] [--dry-run]
          gesture export [<file>]      All gestures and settings as JSON.
          gesture config               The path of the file they are in. Editing it works too.

        THE APP
          gesture status [--json]      Whether gestures work now, and what is missing if they don't.
          gesture permissions [allow]  What macOS has to allow. With allow, opens the place to allow it.
          gesture settings [--json]    How gestures feel, and other settings.
          gesture settings <name> <value>
          gesture open [gestures|settings]
          gesture update [--check]
          gesture quit-bettertouchtool Gesture waits while BetterTouchTool runs, since both would act.
          gesture quit
          gesture version

        EXAMPLES
          gesture set 3-finger-swipe-left --shortcut ctrl+shift+tab
          gesture set 4-finger-swipe-up --window maximize
          gesture set "rest 1 finger, tap right" --shortcut cmd+w --app Safari
          gesture set 3-finger-tap --nothing --app Blender
          gesture set 5-finger-tap --open Notes --wait 0.5 --shortcut cmd+n

        Commands print an error and end with status 1 when something is wrong. Names of gestures can be
        written loosely: "three finger swipe left" is 3-finger-swipe-left.
        """
}
