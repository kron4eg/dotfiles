function opencode-profile --description 'Switch between opencode auth profiles'
    # Switch between different opencode auth profiles under ~/.local/share/opencode/auth.json
    # Profiles are saved as auth-<profile_name>.json in the same directory.
    # The currently active profile name is tracked in current_profile.txt.
    #
    # Usage:
    #   oc-profile                   # interactive menu
    #   oc-profile switch <profile>  # switch directly
    #   oc-profile save <profile>    # save current auth to profile
    #   oc-profile list              # list available profiles
    #   oc-profile current           # show current profile

    # ---------------------------------------------------------------------- #
    # State (global so the nested helpers can share it)
    # ---------------------------------------------------------------------- #
    set -g __oc_base_dir
    set -g __oc_auth_file
    set -g __oc_current_profile_file
    set -g __oc_profiles
    set -g __oc_current_recorded
    set -g __oc_valid_current
    set -g __oc_current_status

    # ---------------------------------------------------------------------- #
    # Utility helpers
    # ---------------------------------------------------------------------- #

    function __oc_die
        printf 'Error: %s\n' "$argv[1]" >&2
        return 1
    end

    function __oc_info
        printf '%s\n' "$argv[1]"
    end

    function __oc_warn
        printf 'Warning: %s\n' "$argv[1]" >&2
    end

    # ---------------------------------------------------------------------- #
    # Path / state setup
    # ---------------------------------------------------------------------- #

    function __oc_get_paths
        if set -q OPENCODE_PROFILE_BASE_DIR
            set -g __oc_base_dir $OPENCODE_PROFILE_BASE_DIR
        else
            set -g __oc_base_dir $HOME/.local/share/opencode
        end
        set -g __oc_auth_file $__oc_base_dir/auth.json
        set -g __oc_current_profile_file $__oc_base_dir/current_profile.txt
        set -g __oc_profiles
        set -g __oc_current_recorded
        set -g __oc_valid_current
        set -g __oc_current_status
    end

    function __oc_ensure_base_dir
        if not test -d $__oc_base_dir
            mkdir -p $__oc_base_dir
            or begin
                __oc_die "Failed to create base directory: $__oc_base_dir"
                return 1
            end
        end
    end

    # ---------------------------------------------------------------------- #
    # Profile list loading
    # ---------------------------------------------------------------------- #

    function __oc_load_profiles
        set -g __oc_profiles

        for path in $__oc_base_dir/auth-*.json
            test -f $path; or continue
            set -l name (basename $path)
            set name (string replace -r '^auth-(.*)\.json$' '$1' -- $name)
            set -ag __oc_profiles $name
        end

        if test (count $__oc_profiles) -gt 0
            set -g __oc_profiles (printf '%s\n' $__oc_profiles | sort)
        end
    end

    # ---------------------------------------------------------------------- #
    # Current profile status
    # ---------------------------------------------------------------------- #

    function __oc_get_current_status
        set -g __oc_current_recorded
        set -g __oc_valid_current
        set -g __oc_current_status

        if test -f $__oc_current_profile_file
            set -l recorded
            read -l recorded <$__oc_current_profile_file
            set -g __oc_current_recorded $recorded
            if test -n "$recorded"; and test -f "$__oc_base_dir/auth-$recorded.json"
                set -g __oc_valid_current $recorded
                set -g __oc_current_status $recorded
            else if test -n "$recorded"
                set -g __oc_current_status "$recorded (profile file missing)"
            else
                set -g __oc_current_status "unset (empty tracking file)"
            end
        else if test -f $__oc_auth_file
            set -g __oc_current_status "unknown (auth.json exists but no profile was ever saved via this tool)"
        else
            set -g __oc_current_status "unset (no auth.json)"
        end
    end

    # ---------------------------------------------------------------------- #
    # Validation
    # ---------------------------------------------------------------------- #

    function __oc_validate_profile_name
        set -l _name $argv[1]
        if test -z "$_name"
            __oc_info 'Profile name cannot be empty.'
            return 1
        end
        if string match -rq '[^A-Za-z0-9_-]' -- $_name
            __oc_info 'Profile name may only contain letters, numbers, underscores, and hyphens.'
            return 1
        end
        return 0
    end

    # ---------------------------------------------------------------------- #
    # Core operations
    # ---------------------------------------------------------------------- #

    function __oc_write_current_profile
        printf '%s\n' $argv[1] >$__oc_current_profile_file
        or begin
            __oc_die 'Failed to update current_profile.txt'
            return 1
        end
    end

    function __oc_switch_to_profile
        set -l _profile $argv[1]
        set -l _source "$__oc_base_dir/auth-$_profile.json"

        if not test -f $_source
            __oc_die "Profile not found: '$_profile'. Run with 'list' to see available profiles."
            return 1
        end

        # Warn if opencode may be running (best-effort; pgrep may not exist everywhere)
        if type -q pgrep; and pgrep -x opencode >/dev/null 2>&1
            __oc_warn "opencode appears to be running. Close it before switching profiles, then restart it."
        end

        cp $_source $__oc_auth_file
        or begin
            __oc_die "Failed to copy profile to auth.json"
            return 1
        end
        __oc_write_current_profile $_profile
        __oc_info "Switched to profile '$_profile'."
    end

    function __oc_save_current_to_profile
        set -l _profile $argv[1]
        set -l _target "$__oc_base_dir/auth-$_profile.json"

        if not test -f $__oc_auth_file
            __oc_die "No auth.json found at '$__oc_auth_file'. Nothing to save."
            return 1
        end

        cp $__oc_auth_file $_target
        or begin
            __oc_die "Failed to save profile '$_profile'"
            return 1
        end
        __oc_write_current_profile $_profile
        __oc_info "Saved current auth.json to profile '$_profile'."
    end

    # ---------------------------------------------------------------------- #
    # CLI mode (non-interactive)
    # ---------------------------------------------------------------------- #

    function __oc_cmd_list
        __oc_load_profiles
        __oc_get_current_status
        __oc_info "Current profile: $__oc_current_status"
        __oc_info ""
        if test (count $__oc_profiles) -eq 0
            __oc_info "No saved profiles found in $__oc_base_dir"
            __oc_info "Tip: run with 'save <name>' to save your current auth.json as a profile."
        else
            __oc_info "Available profiles:"
            for p in $__oc_profiles
                if test "$p" = "$__oc_valid_current"
                    printf '  * %s  (active)\n' $p
                else
                    printf '    %s\n' $p
                end
            end
        end
    end

    function __oc_cmd_current
        __oc_get_current_status
        __oc_info "$__oc_current_status"
    end

    function __oc_cmd_switch
        set -l _target $argv[1]
        if test -z "$_target"
            __oc_die "Usage: oc-profile switch <profile_name>"
            return 1
        end
        __oc_validate_profile_name $_target; or return 1
        __oc_switch_to_profile $_target
    end

    function __oc_cmd_save
        set -l _name $argv[1]
        if test -z "$_name"
            __oc_die "Usage: oc-profile save <profile_name>"
            return 1
        end
        __oc_validate_profile_name $_name; or return 1

        set -l _target "$__oc_base_dir/auth-$_name.json"
        if test -f $_target
            printf "Profile '%s' already exists. Overwrite? [y/N]: " $_name
            set -l _ans
            read -l _ans
            switch $_ans
                case y yes
                    # proceed
                case '*'
                    __oc_info "Aborted."
                    return 0
            end
        end
        __oc_save_current_to_profile $_name
    end

    # ---------------------------------------------------------------------- #
    # Interactive menu
    # ---------------------------------------------------------------------- #

    function __oc_print_header
        printf '\n=== OpenCode Profile Switcher ===\n'
        printf 'Base directory : %s\n' $__oc_base_dir
        printf 'Current profile: %s\n\n' $__oc_current_status
    end

    function __oc_print_profile_list
        if test (count $__oc_profiles) -eq 0
            return 0
        end
        set -l _idx 1
        for _p in $__oc_profiles
            if test "$_p" = "$__oc_valid_current"
                printf '%s) %s  (active)\n' $_idx $_p
            else
                printf '%s) %s\n' $_idx $_p
            end
            set _idx (math $_idx + 1)
        end
    end

    function __oc_prompt_profile_selection
        if test (count $__oc_profiles) -eq 0
            __oc_info "No saved profiles found. Use option 2 to save the current auth.json first."
            return 1
        end

        __oc_print_profile_list

        while true
            printf 'Select a profile [1-%s, q]: ' (count $__oc_profiles)
            set -l _sel
            read -l _sel; or return 1
            switch $_sel
                case q quit
                    return 1
                case ''
                    __oc_info 'Please enter a number or q.'
                case '*'
                    if not string match -rq '^[0-9]+$' -- $_sel
                        __oc_info 'Please enter a number or q.'
                    else if test $_sel -lt 1; or test $_sel -gt (count $__oc_profiles)
                        __oc_info "Please enter a number from 1 to "(count $__oc_profiles)"."
                    else
                        set -l _chosen $__oc_profiles[$_sel]
                        __oc_switch_to_profile $_chosen
                        return 0
                    end
            end
        end
    end

    function __oc_prompt_save_profile_name
        if not test -f $__oc_auth_file
            __oc_info "No auth.json found. Nothing to save."
            return 1
        end

        while true
            if test -n "$__oc_valid_current"
                printf 'Profile name [%s]: ' $__oc_valid_current
            else
                printf 'Profile name: '
            end

            set -l _name
            read -l _name; or return 1

            switch $_name
                case q quit
                    return 1
            end

            if test -z "$_name"; and test -n "$__oc_valid_current"
                set _name $__oc_valid_current
            end

            __oc_validate_profile_name $_name; or continue

            set -l _target "$__oc_base_dir/auth-$_name.json"
            if test -f $_target
                printf "Profile '%s' already exists. Overwrite? [y/N]: " $_name
                set -l _ans
                read -l _ans; or return 1
                switch $_ans
                    case y yes
                        # proceed
                    case q quit
                        return 1
                    case '*'
                        continue
                end
            end

            __oc_save_current_to_profile $_name
            return 0
        end
    end

    function __oc_interactive_menu
        while true
            __oc_load_profiles
            __oc_get_current_status
            __oc_print_header

            printf '1) Switch to a profile\n'
            printf '2) Save current auth.json to a profile\n'
            printf '3) List all profiles\n'
            printf 'q) Quit\n'
            printf '\nChoose an action [1-3, q]: '

            set -l _action
            read -l _action; or set _action q

            printf '\n'
            switch $_action
                case 1
                    __oc_prompt_profile_selection; or true
                case 2
                    __oc_prompt_save_profile_name; or true
                case 3
                    __oc_cmd_list
                case q quit
                    __oc_info "Goodbye."
                    return 0
                case '*'
                    __oc_info "Invalid choice. Please enter 1, 2, 3, or q."
            end
        end
    end

    # ---------------------------------------------------------------------- #
    # Entry point
    # ---------------------------------------------------------------------- #

    __oc_get_paths
    __oc_ensure_base_dir; or return 1

    set -l _cmd
    if set -q argv[1]
        set _cmd $argv[1]
    end

    switch $_cmd
        case switch
            __oc_cmd_switch $argv[2]
        case save
            __oc_cmd_save $argv[2]
        case list
            __oc_cmd_list
        case current
            __oc_cmd_current
        case '' -i
            __oc_interactive_menu
        case -h --help
            printf 'Usage: oc-profile [switch|save|list|current] [profile_name]\n'
            printf '\n  (no args)        interactive menu\n'
            printf '  switch <name>    switch to a saved profile\n'
            printf '  save <name>      save current auth.json as a profile\n'
            printf '  list             list all profiles\n'
            printf '  current          print current profile name\n'
            return 0
        case '*'
            __oc_die "Unknown command: '$_cmd'. Run with --help for usage."
    end
end
