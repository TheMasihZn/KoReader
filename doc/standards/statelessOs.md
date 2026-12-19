# The OS is stateless; seeds and checkpoints

- **Standard:** All state lives in Q (.record entropy frames); seed = whatever predicts the next frame with 100% accuracy; outside inputs are always written; a snapshot is small enough for an LLM to regenerate in one shot.
- **Applies to:** The OS core.
- **Function (input → output):** power cut → resume from the last checkpoint by integration
- **Check / run:** manual review → doc/statelessOs.md
- **Set in:** doc/statelessOs.md; https://claude.ai/chat/586ad0f5-64ed-4060-9088-8e1af78b4b02 (2026-12-15/16)
