# Idea: hold delete and drag to delete (parked)

Parked 2026-12-11. Build only when Carlos asks. This is an interaction idea for moving through text while you delete. It is not a planned feature.

## What it is

The source is a prototype by Mike Lee (@mikelikesdesign), posted Dec 1, 2026. The video will be deleted, so the frames below are the record.

- Tap delete once to remove one character, as normal.
- Long press delete to start a scrub. The keyboard fades back, and a red caret takes over in the text.
- Drag left and right to preview deleting inside the current line. The text that would go turns light (about 30% opacity). It snaps to word starts.
- Drag up and down to switch to line mode. Vertical movement sets how many lines go, and horizontal movement trims the active line.
- Nothing is deleted until you let go. Let go to delete what is light, or drag back to where you started to cancel.
- A metallic "comet" trail follows the caret as it moves (a Metal shader).

What makes it good: you see the whole deletion before it happens, and the caret glides instead of jumping. It is a calm way to remove a sentence or a few lines with one thumb.

| Keyboard | Inline scrub | Line mode | After release |
|---|---|---|---|
| ![](images/hold-delete-drag/1-keyboard.jpg) | ![](images/hold-delete-drag/2-inline-scrub.jpg) | ![](images/hold-delete-drag/3-line-mode.jpg) | ![](images/hold-delete-drag/4-released.jpg) |

## Code

There is public code, MIT licensed: `mikelikesdesign/SwiftUI-experiments`, folder `keyboard-delete/` (added 2026-12-11).

- `KeyboardPrototypeViewController.swift` (~1,700 lines, UIKit) has the gesture, the previews, word and line snapping, and the glide. Useful tuning values: preview alpha 0.30, axis switch after 16 pt, 30 pt of vertical drag per line, word snap radius 9 pt, touch smoothing 0.34, caret glide on a display link.
- `CaretTrail.metal` is the comet trail, used from SwiftUI through `.colorEffect(ShaderLibrary.caretTrail(...))`.

## The catch for Lineform

**The prototype draws its own keyboard.** Its delete key is a button the app owns, with a `UILongPressGestureRecognizer` on it. iOS does not let an app catch a long press or a drag on the system keyboard's delete key, and Lineform uses the system keyboard. So this cannot be copied as is.

Options to look at if it comes back:
1. Put a delete-scrub control in Lineform's own bar above the keyboard, or as a gesture on the text itself (for example, a two-finger drag). It is the same preview-then-commit behavior, started from somewhere the app owns.
2. Use only the preview-then-commit part (light text, delete on release) for an existing selection gesture.
3. A custom keyboard is out. It would break the native feel: Lineform uses stock Apple components.

On Mac, the same preview could work as a modifier plus drag, but that has not been thought through.

## Open questions

- Does it get in the way of the system's own space-bar trackpad cursor?
- Undo: one release should be one undo step.
- VoiceOver: the prototype adds a delete action. Lineform would need the same.
- Is the metal trail calm enough for Lineform, or should only the glide and the fade stay?
