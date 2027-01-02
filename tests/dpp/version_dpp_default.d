module dpp_version_dpp_default;

version (Dpp)
{
}
else
    static assert(false, "Dpp must be predefined in default D++ mode");

version (DppTransition)
    static assert(false, "DppTransition must require -transition");
