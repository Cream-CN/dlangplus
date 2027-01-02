// FLAGS: -transition
module dpp_version_dpp_transition;

version (Dpp)
{
}
else
    static assert(false, "Dpp must be predefined in transition mode");

version (DppTransition)
{
}
else
    static assert(false, "DppTransition must be predefined under -transition");
