// FLAGS: -legacy-d -transition
module dpp_version_dpp_legacy_transition_ok;

version (Dpp)
    static assert(false, "Dpp must not be predefined in legacy D mode");

version (DppTransition)
    static assert(false, "DppTransition must not be predefined in legacy D mode");
