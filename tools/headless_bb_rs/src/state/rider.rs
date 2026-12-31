//! Rider commands are not weapon slots. Keep their exact keys and the live
//! usability window without displacing items from MAX_SKILL_SLOTS.
use super::FlatActor;

pub const RIDER_FIRST: u8 = 109;
pub const RIDER_LAST: u8 = 126;
const LIVE: u32 = 1 << 31;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum RiderAction {
    Charge = 109,
    Spectral = 110,
    Beast = 111,
    Wheel = 112,
    Bite = 113,
    Venom = 114,
    Web = 115,
    Devour = 116,
    Rise = 117,
    Land = 118,
    Buffet = 119,
    Over = 120,
    Mark = 121,
    Scavenge = 122,
    Bone = 123,
    Spit = 124,
    Ember = 125,
    Shriek = 126,
}

impl RiderAction {
    pub const ALL: [Self; 18] = [
        Self::Charge,
        Self::Spectral,
        Self::Beast,
        Self::Wheel,
        Self::Bite,
        Self::Venom,
        Self::Web,
        Self::Devour,
        Self::Rise,
        Self::Land,
        Self::Buffet,
        Self::Over,
        Self::Mark,
        Self::Scavenge,
        Self::Bone,
        Self::Spit,
        Self::Ember,
        Self::Shriek,
    ];
    pub fn from_kind(kind: u8) -> Option<Self> {
        Self::ALL
            .get(kind.checked_sub(RIDER_FIRST)? as usize)
            .copied()
    }
    pub fn from_sid(sid: &str) -> Option<Self> {
        Some(match sid {
            "actives.pale_mounted_charge" => Self::Charge,
            "actives.pale_spectral_charge" => Self::Spectral,
            "actives.pale_beast_charge" => Self::Beast,
            "actives.pale_wheel_about" => Self::Wheel,
            "actives.pale_mount_bite" => Self::Bite,
            "actives.pale_mount_serpent_bite" => Self::Venom,
            "actives.pale_mount_web" => Self::Web,
            "actives.pale_mount_devour" => Self::Devour,
            "actives.pale_take_off" => Self::Rise,
            "actives.pale_land" => Self::Land,
            "actives.pale_wing_buffet_takeoff" => Self::Buffet,
            "actives.pale_fly_over" => Self::Over,
            "actives.pale_eagle_mark" => Self::Mark,
            "actives.pale_vulture_scavenge" => Self::Scavenge,
            "actives.pale_mount_bone_dragon_breath" => Self::Bone,
            "actives.pale_mount_wyvern_spit" => Self::Spit,
            "actives.pale_mount_vulture_ember" => Self::Ember,
            "actives.pale_mount_bat_shriek" => Self::Shriek,
            _ => return None,
        })
    }
    pub const fn sid(self) -> &'static str {
        match self {
            Self::Charge => "actives.pale_mounted_charge",
            Self::Spectral => "actives.pale_spectral_charge",
            Self::Beast => "actives.pale_beast_charge",
            Self::Wheel => "actives.pale_wheel_about",
            Self::Bite => "actives.pale_mount_bite",
            Self::Venom => "actives.pale_mount_serpent_bite",
            Self::Web => "actives.pale_mount_web",
            Self::Devour => "actives.pale_mount_devour",
            Self::Rise => "actives.pale_take_off",
            Self::Land => "actives.pale_land",
            Self::Buffet => "actives.pale_wing_buffet_takeoff",
            Self::Over => "actives.pale_fly_over",
            Self::Mark => "actives.pale_eagle_mark",
            Self::Scavenge => "actives.pale_vulture_scavenge",
            Self::Bone => "actives.pale_mount_bone_dragon_breath",
            Self::Spit => "actives.pale_mount_wyvern_spit",
            Self::Ember => "actives.pale_mount_vulture_ember",
            Self::Shriek => "actives.pale_mount_bat_shriek",
        }
    }
    pub const fn bucket(self) -> usize {
        match self {
            Self::Devour | Self::Scavenge => 3,
            Self::Wheel | Self::Rise | Self::Land | Self::Over => 4,
            Self::Web | Self::Buffet | Self::Mark | Self::Shriek => 6,
            Self::Charge
            | Self::Spectral
            | Self::Beast
            | Self::Bite
            | Self::Venom
            | Self::Bone
            | Self::Spit
            | Self::Ember => 7,
        }
    }
    pub fn store(self, a: &mut FlatActor, usable: bool) {
        a.live_rider_actions |= LIVE;
        if usable {
            a.live_rider_actions |= 1 << (self as u8 - RIDER_FIRST);
        }
    }
    pub fn ready(self, a: &FlatActor) -> bool {
        a.live_rider_actions & LIVE == 0
            || a.used_skill != 0
            || a.quick_hands_spent != a.live_qhs_at_root
            || a.sim_swapped_in_turn != 0
            || a.tiles_moved != a.live_tiles_moved_at_root as i8
            || a.live_rider_actions & (1 << (self as u8 - RIDER_FIRST)) != 0
    }
}
