#!/usr/bin/env fish

set -g root (path resolve (status dirname)/..)
set -g yaml $root/repos.yaml
set -g fields url branch description tags setup_commands worktree_links checkout
cd $root; or exit 1

function fail
    echo "❌ $argv" >&2
    exit 1
end

function cancelled
    echo Cancelled.
    exit 130
end

function prompting
    test "$usage_yes" != true; and isatty stdin
end

function spec -a key
    switch $key
        case url
            echo repo_url\ntext\n'Repo URL (SSH or HTTPS)'
        case branch
            echo branch\ntext\n'Branch to track'
        case description
            echo description\nblock\n'Description, written for agents'
        case tags
            echo tags\ntags\nTags
        case setup_commands
            echo setup_commands\nlist\n'Setup commands, comma-separated'
        case worktree_links
            echo worktree_links\nlist\n'Git-ignored files linked into worktrees, comma-separated'
        case checkout
            echo checkout\nbool\n'Check it out? (false = catalogue only)'
    end
end

function prompt -a kind header current
    command -q gum; or fail "gum is not installed. Run: mise install"
    switch $kind
        case text list
            set -g answer "$(gum input --header $header --value $current --char-limit 0)"
        case block
            set -g answer "$(gum write --header $header --value $current --char-limit 0 --width 80 --height 10)"
        case bool
            set -g answer "$(gum choose --header $header --selected $current true false)"
        case tags
            set -l picked (yq '.repos[].tags[]' $yaml | sort -u | gum filter --no-limit --header $header --selected $current); or return
            set -l extra "$(gum input --header 'New tags, comma-separated' --char-limit 0)"; or return
            set -g answer "$(string join , -- $picked $extra)"
            return 0
    end
end

function resolve -a var kind header default
    set -l env usage_$var
    if set -q $env
        set -g answer $$env
    else if prompting
        prompt $kind $header $default
        return
    else
        set -g answer $default
    end
    return 0
end

function pick_repo
    if set -q usage_name
        set -g picked $usage_name
    else if prompting
        set -g picked (yq '.repos[].name' $yaml | gum filter --header Repo); or cancelled
        set -q picked[1]; or cancelled
    else
        fail "--name is required."
    end
    has_repo $picked; or fail "'$picked' is not in repos.yaml."
end

function has_repo -a name
    set -lx NAME $name
    yq -e '.repos[] | select(.name == strenv(NAME))' $yaml >/dev/null 2>&1
end

function current_value -a name key kind
    set -lx NAME $name
    set -lx KEY $key
    switch $kind
        case list tags
            yq '.repos[] | select(.name == strenv(NAME)) | (.[strenv(KEY)] // []) | join(",")' $yaml
        case bool
            yq '.repos[] | select(.name == strenv(NAME)) | .[strenv(KEY)] // true' $yaml
        case '*'
            yq '.repos[] | select(.name == strenv(NAME)) | .[strenv(KEY)] // ""' $yaml
    end
end

function yq_write -a expr
    set -l before (mktemp)
    set -l restored (mktemp)
    cp $yaml $before
    if not yq -i $expr $yaml
        cp $before $yaml
        rm -f $before $restored
        fail "yq could not apply: $expr"
    end
    awk '
        NR == FNR {
            if (blank && /^([^ ]|  [-#])/) { gap[$0] = 1; pair[last SUBSEP $0] = 1 }
            seen[$0]++
            blank = ($0 == "")
            if (!blank) last = $0
            next
        }
        FNR > 1 && prev != "" && ((prev SUBSEP $0) in pair || ($0 in gap && seen[$0] == 1)) { print "" }
        { print; prev = $0 }
    ' $before $yaml >$restored
    and cat $restored >$yaml
    rm -f $before $restored
end

function set_field -a name key kind value
    set -lx NAME $name
    set -lx KEY $key
    set -l op
    switch $kind
        case text
            set value (string trim -- $value)
            set op '.[strenv(KEY)] = strenv(VALUE)'
        case block
            set value "$(string trim -- $value)"
            set op '.[strenv(KEY)] = strenv(VALUE) | .[strenv(KEY)] style="literal"'
        case list tags
            set value "$(string split , -- $value | string trim | string match -v '')"
            set op '.[strenv(KEY)] = (strenv(VALUE) | split("\n"))'
        case bool
            set op '.[strenv(KEY)] = (strenv(VALUE) == "true")'
    end
    if test -z "$value"
        yq_write 'del(.repos[] | select(.name == strenv(NAME)) | .[strenv(KEY)])'
        return
    end
    test $kind = block; and set value $value\n
    set -lx VALUE $value
    yq_write "with(.repos[] | select(.name == strenv(NAME)); $op)"
end

function cmd_add
    resolve repo_url text (spec url)[3] ''; or cancelled
    set -l url (string trim -- $answer)
    test -n "$url"; or fail "--repoUrl is required."
    set -l slug (string replace -r '^git@[^:]+:' '' -- $url | string replace -r '^[a-z+]+://[^/]+/' '' | string replace -r '\.git$' '')

    resolve name text Name (path basename $slug); or cancelled
    set -l name (string trim -- $answer)
    string match -qr '^[A-Za-z0-9._-]+$' -- $name; or fail "'$name' is not a usable directory name."
    has_repo $name; and fail "'$name' is already in repos.yaml."

    set -l github
    if not set -q usage_branch; or not set -q usage_description
        set github (gh repo view $slug --json defaultBranchRef,description --jq '.defaultBranchRef.name, .description' 2>/dev/null)
    end
    set -l default_branch main
    test -n "$github[1]"; and set default_branch $github[1]

    resolve branch text (spec branch)[3] $default_branch; or cancelled
    set -l branch (string trim -- $answer)
    test -n "$branch"; or set branch $default_branch
    resolve description block (spec description)[3] "$(string join \n -- $github[2..])"; or cancelled
    set -l description $answer
    resolve tags tags (spec tags)[3] ''; or cancelled
    set -l tags $answer
    resolve setup_commands list (spec setup_commands)[3] ''; or cancelled
    set -l setup_commands $answer
    resolve worktree_links list (spec worktree_links)[3] ''; or cancelled
    set -l worktree_links $answer

    set -l mode clone
    if test "$usage_checkout" = false
        set mode catalogue
    else if test "$usage_no_clone" = true
        set mode later
    else if not set -q usage_checkout; and prompting
        set -l choice (gum choose --header 'Check it out?' 'Clone it now' 'Clone it later with mise run setup' 'Catalogue only (checkout: false)'); or cancelled
        switch $choice
            case 'Clone it later*'
                set mode later
            case 'Catalogue only*'
                set mode catalogue
        end
    end

    set -lx NAME $name
    set -lx URL $url
    set -lx BRANCH $branch
    yq_write '.repos += [{"name": strenv(NAME), "url": strenv(URL), "branch": strenv(BRANCH)}]'
    set_field $name tags tags $tags
    set_field $name description block $description
    set_field $name setup_commands list $setup_commands
    set_field $name worktree_links list $worktree_links
    test $mode = catalogue; and set_field $name checkout bool false

    switch $mode
        case catalogue
            echo "✅ Catalogued '$name' (checkout: false)."
            return
        case later
            echo "✅ Added '$name'. Clone it with: mise run setup"
            return
    end
    echo "✅ Added '$name'."
    if test -e $name
        echo "⚠️  '$name/' already exists, so it was not cloned."
        return
    end
    echo "📦 Cloning $name ($branch)…"
    git clone -b $branch $url $name; or fail "Clone failed. The entry stays; retry with: mise run setup"
    $root/.scripts/_run-commands.sh $name $name $yaml; or fail "Setup commands failed in '$name/'."
    echo "✅ '$name' is checked out and provisioned."
end

function cmd_edit
    pick_repo
    set -l name $picked

    set -l chosen
    for key in $fields
        set -q usage_(spec $key)[1]; and set -a chosen $key
    end
    if not set -q chosen[1]
        prompting; or fail "Pass at least one field to change. See: mise run edit-repo --help"
        set chosen (printf '%s\n' $fields | gum choose --no-limit --header "Fields to change in $name"); or cancelled
        set -q chosen[1]; or cancelled
    end

    set -l values
    for key in $chosen
        set -l s (spec $key)
        resolve $s[1] $s[2] $s[3] "$(current_value $name $key $s[2])"; or cancelled
        test $key = url -a -z "$(string trim -- $answer)"; and fail "url cannot be empty."
        set -a values $answer
    end

    for i in (seq (count $chosen))
        set_field $name $chosen[$i] (spec $chosen[$i])[2] $values[$i]
    end
    echo "✅ Updated '$name': "(string join ', ' -- $chosen)
end

function cmd_rm
    pick_repo
    set -l name $picked

    if test "$usage_keep_files" != true
        if test -d $name
            set -l primary (path resolve $name)
            set -l linked (git -C $name worktree list --porcelain 2>/dev/null | string replace -rf '^worktree ' '' | string match -v -- $primary)
            if set -q linked[1]
                echo "❌ Remove linked worktrees before removing '$name':"
                printf '  • %s\n' $linked
                echo "   Use 'mise run wt list $name' and 'mise run wt rm $name <branch>'."
                exit 1
            end
            set -l risks (bash -c 'source "$1"; repo_risks "$2" all' _ $root/.scripts/_repo-safety.sh $name)
            if set -q risks[1]
                echo "⚠️  '$name' holds work that is not on a remote:"
                printf '   • %s\n' $risks
                test "$usage_force" = true; or fail "Refusing to delete it. Push or discard the work, or pass --force."
                echo "   Proceeding anyway (--force)."
            end
        end
        if test "$usage_yes" != true
            isatty stdin; or fail "No terminal to confirm on. Re-run with --yes if you meant it."
            command -q gum; or fail "gum is not installed. Run: mise install"
            if not gum confirm "Remove '$name' and delete its files?"
                echo Aborted.
                exit 0
            end
        end
    end

    if command -q codebase-memory-mcp
        set -l project (string trim -l -c / -- $root/$name | string replace -a / -)
        codebase-memory-mcp cli delete_project "{\"project\": \"$project\"}" >/dev/null 2>&1
    end

    if test "$usage_keep_files" != true -a -d $name
        rm -rf $name
        echo "🗑️  Removed '$name/'."
    end

    set -lx NAME $name
    yq_write 'del(.repos[] | select(.name == strenv(NAME)))'
    echo "✅ Removed '$name' from repos.yaml."
end

switch "$argv[1]"
    case add
        cmd_add
    case edit
        cmd_edit
    case rm
        cmd_rm
    case '*'
        fail "Run this through mise: mise run add-repo | edit-repo | rm-repo"
end
