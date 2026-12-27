# A Blender edit on a private Collie desktop

Use this example to hand a visual edit to Collie and open the result on a free
Hyprland workspace. Start with a trusted, self-contained `.blend` file of up to
64 MiB. Pack its external assets first. The model used for the Scout demo was
built separately. This example repeats the visual editing and handoff steps.

Astra delegates the edit to Terra. Terra sees the private desktop at 960 × 540
and chooses each input after inspecting a screenshot. There are no recorded
mouse coordinates. The host checks for a successful worker report, a final
view and changed file contents. Inspect the result in Blender to check the art.

## Setup

Run from the repository root with rootless Podman, pasta and an unpacked
Blender Linux distribution. The demo was tested on x86-64 with Blender 5.2.2.
Recording uses FFmpeg with libx264. Use the existing desktop build and
[Linux desktop image](../linux-desktop/Containerfile), or build them once.

```sh
./build.sh desktop
podman build -t localhost/collie-youtube-demo:2 examples/linux-desktop
```

Compile the runner and set the input paths. This example uses mise to find the
Blender distribution. For other installations, set `blender` to the absolute
path to the executable inside the unpacked distribution.

```sh
export FLEXSCRIPT_LIB="$PWD/flexscript/libs"
build/compiler examples/blender-workspace/run.flex -o build/blender-demo
blender="$(mise which blender)"
scene="$HOME/Documents/Collie/Scout/Scout.blend"
```

The example normally uses `build/collie-desktop`. Pass
`--out "$HOME/.local/opt/collie"` to use an installed Collie package instead.

## Try it

Check the private display and the recorder without calling a model. This
captures the launcher for two seconds. Each invocation needs a new output
directory under an existing parent.

```sh
build/blender-demo --blender "$blender" --scene "$scene" \
  --smoke --record --output build/blender-check
```

The live run uses your signed-in Codex account and sends the goal and private
desktop screenshots to the models. The following goal assumes the selected
object controls the head. Adapt it to your scene. The visual worker can type
only literal text included in the goal, so include the permitted Blender
transform sequences when using keyboard input.

```sh
build/blender-demo --blender "$blender" --scene "$scene" \
  --output build/blender-edit --record --workspace 9 \
  --goal 'Head Tilt is already selected. Turn the head slightly toward the viewer. Move the pointer into the viewport without clicking the model. Choose one literal string from rz12, rz15, rz18 or rz22 based on the visible pose. Send the whole string with one type action. Check the rotation preview and press Enter. Confirm only the head moved.'
```

If Scout is still open on workspace 9, choose an unused number or omit
`--workspace` to save without opening a native window.
On Hyprland with Lua dispatchers, the runner requests
a silent launch, checks the window and leaves Blender open for you. The
default Omarchy shortcut for workspace 9 is **Super+9**.

Find the edited scene in `Model.blend`, the worker result in `report.json`
and the optional silent recording in `action.mp4` under the new directory.
The **Portrait** tab in Scout contains a still from its original pose.
Press **Home** over the image to fit it on a smaller screen. Render again
with **F12** to see a changed pose under the studio lighting.

## Boundaries

The runner uses a temporary Collie profile. It mounts the Blender distribution
read-only and gives the guest a fresh directory with one copied scene.
The input directory, host display and host keyboard stay outside the guest.
Blender runs in offline mode with automatic script execution disabled. The
standard Collie container still has its normal network configuration. Keep
private material out of the scene and prompt.

The runner cancels unexpected permission requests. A blocked worker or an
unchanged file prevents the native launch. Only the optional final launch
uses Hyprland. The worker has already stopped when you take over.
