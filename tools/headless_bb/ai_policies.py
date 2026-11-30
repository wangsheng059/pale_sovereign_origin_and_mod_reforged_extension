"""Tactical AI Policies for the Headless Battle Brothers + Reforged Engine.

Provides:
1. `VanillaReforgedPolicy`: Faithful baseline port of Vanilla v1.5.2.2 + Reforged 0.9.3
   enemy AI (`military_melee_agent`, `military_ranged_agent`, `rf_military_fencer_agent`,
   `rf_military_sergeant_agent`, `zombie_agent`).
2. `CrownJewelsAutopilotPolicy(params)`: Streamlined player Autopilot policy built directly
   on top of the `VanillaReforgedPolicy` movement/weapon backbone, adding ONLY the proven
   Crown Jewels (5 Locked User Doctrines + 4 Vanilla/Reforged parity fixes + parameterized
   Ataraxos counterfactual EV priors for high-speed ablation and optimization).
"""

from __future__ import annotations

from .policies import (
    DEFAULT_CROWN_PARAMS,
    CrownJewelsAutopilotPolicy,
    VanillaReforgedPolicy,
)

__all__ = [
    "DEFAULT_CROWN_PARAMS",
    "VanillaReforgedPolicy",
    "CrownJewelsAutopilotPolicy",
]
