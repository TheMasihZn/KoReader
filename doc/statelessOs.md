# Stateless OS: seeds, checkpoints, shared desktop

Stated by Masih on 2026-12-15. Labels: [MASIH] his rule or definition, [KNOWN] established, [GUESS] not measured yet.
Notation: 𝛛_t(X) = the difference of X over t; division as · 1/x; full entity names.

## Rules

1. [MASIH] The OS itself is stateless. All state lives in the central memory (Q, `.record` files = entropy frames).
   Everything connected to that memory is stateful; the OS is not.
2. [MASIH] Save everything that cannot be regenerated. Of anything that passes straight through, save only its
   most complete version; the rest must be regenerable from it.
3. [MASIH] **Seed** = everything needed to predict the next frame with 100% accuracy.
   [KNOWN] This holds only while no new outside input arrives, so outside inputs (touch, voice, camera, messages)
   are part of the seed and are always written, append-only.
4. [MASIH] Take information derivatives of the state until what is left can be written in real time; to restore,
   integrate (algorithmically, the formulas are known) from the last checkpoint. After a power cut the OS resumes
   from there, not from boot.
5. [MASIH] A snapshot must be small enough for an LLM to regenerate it in ONE shot. If it is not, take several
   smaller snapshots instead of one of the complex state.
6. [MASIH] One desktop, shared by all devices; its freeform pieces are delegated to different screens/devices.
   Each piece is rendered statelessly from the shared state.

## Pixels are not saved

[KNOWN] A screen frame is a deterministic function of the UI state: `Frame(t) = Render(UI_state(t))`.
So the seed of the screen is `UI_state` (widget tree, window places, scroll positions, text in fields, inputs),
not pixels. Pixels that come from outside (camera, video, a drawing) are inputs and are saved as `.record`.

## Checkpoint + derivatives

    State(t_n) = State(t_checkpoint) + Σ_{k = checkpoint+1 .. n} 𝛛_t(State)(t_k)

- Each 𝛛_t(State) is one small append-only line (a delta), cheap enough to write in real time.
- The more deltas since the checkpoint, the slower the restore, so an integral (a new checkpoint) is taken
  regularly (the Φnow integral of the snapshots):

      Delta_count_max = (Restore_time_budget − Checkpoint_load_time) · 1/Replay_time_per_delta

- [GUESS] Writing deltas in batches about every 100 ms loses at most the last 100 ms on a power cut and spares
  the flash from many tiny writes. To be measured on the Fold.

## LLM is the same pattern

[KNOWN] For an LLM the prompt is the seed and the KV cache is the computed integral. llama.cpp can save the
KV cache to a file and load it back, which skips recomputing the whole chat. KV cache: large, fast restore.
Prompt: small, slow restore. A checkpoint is where those two are balanced.

## Shared desktop over many devices

Every pixel of the shared desktop belongs to exactly one device:

    Σ_device Mask_device = 1
    Desktop_frame = Σ_device Mask_device · Render_device(Shared_state)

- A device renders only its mask; if it leaves, its mask is handed to another device, which reads the shared
  state and continues (rendering is stateless).
- Damage mask (same day): only pixels whose mask is 1 in the next frame are computed; the rest keep their old
  value. Pixels waiting for data show a blurred copy of the previous frame and are streamed in as they arrive;
  when the mask is complete, the frame is saved as a video frame.

      Frame(t₁) = Mask(t₁) · New_pixels(t₁) + (1 − Mask(t₁)) · Frame(t₀)
      Shown_pixel = Loaded · New_pixel + (1 − Loaded) · Blur(Frame(t₀))

## Real limit

[KNOWN] Android (and the laptop's Linux) still boots after a power cut. What does not start from zero is
our OS: windows, scroll positions, half-typed text, the LLM context.

## Related

InfiniFrame (0 Hz idle), `doc/sharedSpaceProtocol.md`, snapshot command 0002 and the Φnow integral,
`.record`, device mesh, io-decision-layer, `apps/kos/services.lua` (every service is a switch).
