# Manual checks and troubleshooting

| Check | Result or next check |
| --- | --- |
| Video behind Finder, icon selection, use another app, quit | Owner passed all four on the first desktop build. Window Server ordering recorded in progress.md. |
| M2 two displays and negative origins | Integration test created and restored sessions on both attached 3440 × 1440 displays. Inspect the physical image on both after changing arrangement. |
| Disconnect and reconnect | Pending. Assign different clips. Disconnect one monitor, wait, reconnect and confirm its assignment returns once. Check the other monitor throughout. |
| Real sleep/wake, lock/unlock, user switch | Pending. Pause one screen first. Confirm that screen stays paused after each transition. The integration test covers overlapping simulated sleep reasons. |
| Multiple Spaces, fullscreen, Mission Control, Show Desktop, widgets, Stage Manager | Pending. Switch between a normal Space and a fullscreen app. Check ordering, focus and window count. No automatic coverage detector is enabled. |
| Library and editor, light and dark | Rendered representative content in both appearances. View captures show the sidebar, thumbnail, trim fields and settings controls. They omit the live video surface and native toolbar material. |
| Resize, keyboard, VoiceOver, Increase Contrast, Reduce Motion | Native controls and no custom navigation animations. Check the full import, assign, edit and recovery flow interactively. |
| Missing file / unsupported codec | Automated missing-file rejection passed. Move a referenced file and relaunch. Choose Relink File in its library inspector, then Set Wallpaper. |
| Trim, crop, SDR effects | Automated filtered trim played through two loops. Compare the editor and desktop on representative footage. They use the same canvas and treatment. |
| HDR, mixed DPI, portrait, mirroring | Pending on suitable media or hardware. Color fidelity of filtered HDR is unverified. |
| Soak / crash recovery | 150 player replacements passed. Run for an extended desktop session, switch clips, track memory and quit. Check underlying wallpaper after a forced termination. |
| Fresh recipient Mac | Pending independent downloaded-install check. Verify the DMG and launch from Applications on another Apple silicon Mac. |

## Troubleshooting

If the desktop stays still, open the menu and check for Pause, Low Power Mode or thermal pressure. Select the intended display. Choose Show in Test Window to inspect the same decoder and clip in an ordinary window. Return using Show on Desktop.

If a file is missing, reconnect its drive or choose the file again. For a library reference, use Relink File followed by Set Wallpaper. A reference must remain readable for playback. The underlying system wallpaper is the fallback when a restored file cannot open.

Quality preferences currently use the original video for all three profiles. Proxy generation, scheduling, watched folders and synchronized panorama belong to later milestones. HDR effects, lock-screen playback and automatic fullscreen pause have no verified support. Sign-in registration can require approval in System Settings.

The app uses accessory activation and public AppKit, Core Graphics and AVFoundation APIs. It does not request Accessibility, Screen Recording, administrator access or Full Disk Access.

The render test decoded the same SDR frame with and without dimming. Summed mean RGB fell from 552 to 404. The preview and desktop canvas produced the same normalized image frame for Fit on a 3440 × 1440 target. The editor now uses the selected monitor's aspect ratio and pixel dimensions. Human inspection of HDR luminance, complex crop settings and color remains open.

Scripts/extra-fixtures.sh generates portrait time-counter, variable-rate, seamless solid-color and 10-bit HEVC fixtures. The HEVC fixture is tagged BT.2020 with the PQ transfer function. AVFoundation decoded the tagged fixture and looped twice. Its synthetic pixel values do not provide a calibrated luminance reference.
