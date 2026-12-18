# Flux prompt for Bash, rendered from the current palette on every color change.
# Don't edit this file: press the edit button on the "Bash prompt" tile in
# Settings > Theme > App theming to get your own copy of the template.
#
#   ~/flux trunk ⇡2 ⇣1 ≡1 +3 !2 ?1 $
#
#   ⇡ commits to push   ⇣ commits to pull   ≡ stashes   󰅤 no upstream
#   ~ conflicts   + staged   ! changed   ? untracked   REBASE 2/5, MERGING...
#
# Set these in ~/.bashrc, before this file is sourced or at any later time:
#   FLUX_PROMPT_UNTRACKED=0   skip untracked files (faster in huge repos)
#   FLUX_PROMPT_DIRS=3        folders to keep before the path is shortened

[[ $- == *i* ]] || return 0
# Another prompt framework already owns the prompt. oh-my-bash only does
# with a theme: OSH_THEME="" leaves the prompt to Flux.
[[ -n ${STARSHIP_SHELL-}${OSH_THEME-}${BASH_IT-} ]] && return 0

if [[ $TERM == linux ]]; then
  # The virtual console has no truecolor and no Nerd Font.
  __fp_pri='\[\e[34m\]' __fp_sec='\[\e[36m\]' __fp_ter='\[\e[33m\]' __fp_err='\[\e[31m\]'
  __fp_fg='\[\e[37m\]' __fp_dim='\[\e[90m\]'
  __fp_chip='' __fp_chip_bg='' __fp_dir='' __fp_dir_bg='' __fp_root='' __fp_root_bg=''
  __fp_cap_l='' __fp_cap_r='' __fp_commit='@' __fp_tag='#' __fp_ahead='^' __fp_behind='v'
  __fp_stash='*' __fp_local='-' __fp_venv='' __fp_job='&' __fp_fail='x'
else
  __fp_pri='\[\e[38;2;{{colors.primary.default.red}};{{colors.primary.default.green}};{{colors.primary.default.blue}}m\]'
  __fp_sec='\[\e[38;2;{{colors.secondary.default.red}};{{colors.secondary.default.green}};{{colors.secondary.default.blue}}m\]'
  __fp_ter='\[\e[38;2;{{colors.tertiary.default.red}};{{colors.tertiary.default.green}};{{colors.tertiary.default.blue}}m\]'
  __fp_err='\[\e[38;2;{{colors.error.default.red}};{{colors.error.default.green}};{{colors.error.default.blue}}m\]'
  __fp_fg='\[\e[38;2;{{colors.on_surface.default.red}};{{colors.on_surface.default.green}};{{colors.on_surface.default.blue}}m\]'
  __fp_dim='\[\e[38;2;{{colors.on_surface_variant.default.red}};{{colors.on_surface_variant.default.green}};{{colors.on_surface_variant.default.blue}}m\]'
  # Chips: the fg color draws the rounded caps, the bg color fills the chip.
  __fp_chip='\[\e[38;2;{{colors.surface_container_highest.default.red}};{{colors.surface_container_highest.default.green}};{{colors.surface_container_highest.default.blue}}m\]'
  __fp_chip_bg='\[\e[48;2;{{colors.surface_container_highest.default.red}};{{colors.surface_container_highest.default.green}};{{colors.surface_container_highest.default.blue}}m\]'
  __fp_dir='\[\e[38;2;{{colors.primary_container.default.red}};{{colors.primary_container.default.green}};{{colors.primary_container.default.blue}}m\]'
  __fp_dir_bg='\[\e[48;2;{{colors.primary_container.default.red}};{{colors.primary_container.default.green}};{{colors.primary_container.default.blue}};38;2;{{colors.on_primary_container.default.red}};{{colors.on_primary_container.default.green}};{{colors.on_primary_container.default.blue}}m\]'
  __fp_root='\[\e[38;2;{{colors.error_container.default.red}};{{colors.error_container.default.green}};{{colors.error_container.default.blue}}m\]'
  __fp_root_bg='\[\e[48;2;{{colors.error_container.default.red}};{{colors.error_container.default.green}};{{colors.error_container.default.blue}};38;2;{{colors.on_error_container.default.red}};{{colors.on_error_container.default.green}};{{colors.on_error_container.default.blue}}m\]'
  __fp_cap_l=$'' __fp_cap_r=$'' __fp_commit=$' ' __fp_tag=$' '
  __fp_ahead='⇡' __fp_behind='⇣' __fp_stash='≡' __fp_local=$'\U000F0164' __fp_venv=$' ' __fp_job='✦'
  __fp_fail='✘'
fi
__fp_bold='\[\e[1m\]' __fp_rst='\[\e[0m\]'
# Bash's own \$: $ for a user, # for root.
__fp_char='\$'

# Puts in REPLY a PS1 piece that shows $1 as is. Branch and folder names can hold
# $(...), backticks or backslashes, so with promptvars on the text stays in an
# array that PS1 only references: what an expansion yields is never expanded again.
declare -ga __fp_t=()
declare -gi __fp_n=0
__flux_prompt_esc() {
  if shopt -q promptvars; then
    __fp_t[__fp_n]=$1
    REPLY="\${__fp_t[$__fp_n]}"
    __fp_n+=1
  else
    # Only a backslash is special here. Spelled as \x5c because matugen eats
    # doubled backslashes when it renders this file.
    local b=$'\x5c'
    REPLY=${1//"$b"/"$b$b"}
  fi
}

# Appends the git chip to $ps (the caller's local). One git call, no other forks
# unless HEAD is detached.
__flux_prompt_git() {
  local dir=$PWD gitdir=${GIT_DIR-} line
  if [[ -z $gitdir ]]; then
    while :; do
      [[ -e $dir/.git ]] && { gitdir=$dir/.git; break; }
      [[ -z $dir ]] && return
      dir=${dir%/*}
    done
    if [[ -f $gitdir ]]; then
      # Worktrees and submodules: .git is a file pointing at the real git dir.
      read -r line < "$gitdir" || return
      gitdir=${line#gitdir: }
      [[ $gitdir == /* ]] || gitdir=$dir/$gitdir
    fi
  fi

  local -a args=(status --porcelain=v2 --branch --show-stash)
  [[ ${FLUX_PROMPT_UNTRACKED:-1} == 0 ]] && args+=(--untracked-files=no)
  local out
  out=$(GIT_OPTIONAL_LOCKS=0 command git "${args[@]}" 2>/dev/null) || return

  local oid= head= upstream= ab=
  local -i ahead=0 behind=0 stash=0 staged=0 changed=0 untracked=0 conflicts=0
  while IFS= read -r line; do
    case $line in
      '# branch.oid '*) oid=${line#'# branch.oid '} ;;
      '# branch.head '*) head=${line#'# branch.head '} ;;
      '# branch.upstream '*) upstream=1 ;;
      '# branch.ab '*)
        ab=${line#'# branch.ab +'}
        ahead=${ab%% *}
        behind=${ab##*-} ;;
      '# stash '*) stash=${line#'# stash '} ;;
      [12]' '*)
        [[ ${line:2:1} != . ]] && staged+=1
        [[ ${line:3:1} != . ]] && changed+=1 ;;
      'u '*) conflicts+=1 ;;
      '? '*) untracked+=1 ;;
    esac
  done <<< "$out"

  # What is in progress, and the branch it started from.
  local op= step= total= from=
  if [[ -d $gitdir/rebase-merge ]]; then
    op=REBASE
    read -r step < "$gitdir/rebase-merge/msgnum"
    read -r total < "$gitdir/rebase-merge/end"
    read -r from < "$gitdir/rebase-merge/head-name"
  elif [[ -d $gitdir/rebase-apply ]]; then
    op=AM/REBASE
    [[ -f $gitdir/rebase-apply/rebasing ]] && op=REBASE
    [[ -f $gitdir/rebase-apply/applying ]] && op=AM
    read -r step < "$gitdir/rebase-apply/next"
    read -r total < "$gitdir/rebase-apply/last"
    [[ -f $gitdir/rebase-apply/head-name ]] && read -r from < "$gitdir/rebase-apply/head-name"
  elif [[ -f $gitdir/MERGE_HEAD ]]; then op=MERGING
  elif [[ -f $gitdir/CHERRY_PICK_HEAD ]]; then op=CHERRY-PICK
  elif [[ -f $gitdir/REVERT_HEAD ]]; then op=REVERTING
  elif [[ -f $gitdir/BISECT_LOG ]]; then op=BISECTING
  fi
  from=${from#refs/heads/}

  local icon= name=$head
  if [[ $head == '(detached)' ]]; then
    if [[ -n $from && $from != detached* ]]; then
      name=$from
    elif name=$(command git describe --tags --exact-match HEAD 2>/dev/null); then
      icon=$__fp_tag
    else
      icon=$__fp_commit name=${oid:0:7}
    fi
  fi

  __flux_prompt_esc "$name"
  ps+=" $__fp_chip$__fp_cap_l$__fp_chip_bg$__fp_pri$icon$__fp_fg$__fp_bold$REPLY$__fp_rst$__fp_chip_bg"

  [[ -n $op ]] && ps+=" $__fp_err$__fp_bold$op${step:+ $step/$total}$__fp_rst$__fp_chip_bg"
  if [[ $head != '(detached)' ]]; then
    if [[ -z $upstream ]]; then
      ps+=" $__fp_dim$__fp_local"
    elif [[ -z $ab ]]; then
      ps+=" $__fp_err$__fp_local gone"
    fi
  fi
  (( ahead )) && ps+=" $__fp_pri$__fp_ahead$ahead"
  (( behind )) && ps+=" $__fp_ter$__fp_behind$behind"
  (( stash )) && ps+=" $__fp_sec$__fp_stash$stash"
  (( conflicts )) && ps+=" $__fp_err~$conflicts"
  (( staged )) && ps+=" $__fp_pri+$staged"
  (( changed )) && ps+=" $__fp_ter!$changed"
  (( untracked )) && ps+=" $__fp_dim?$untracked"
  ps+="$__fp_rst$__fp_chip$__fp_cap_r$__fp_rst"
}

__flux_prompt() {
  local -i ec=$?
  local ps= REPLY
  __fp_t=() __fp_n=0

  # A blank line before every prompt but the first: the chips fill the whole
  # cell height, so two prompts in a row would touch otherwise.
  if [[ -n ${__fp_started-} ]]; then
    ps='\n'
  else
    __fp_started=1
  fi

  # user@host only where it matters: over SSH, or as someone else.
  if [[ -n ${SSH_CONNECTION-}${SSH_TTY-} ]]; then
    ps+="$__fp_dim\u@\h$__fp_rst "
  fi

  # Path, with ~ for home and the middle folders dropped when it gets long.
  local p=$PWD tail= rest i
  local -i keep=${FLUX_PROMPT_DIRS:-3}
  if [[ -n $HOME && ( $p == "$HOME" || $p == "$HOME"/* ) ]]; then
    p="~${p#"$HOME"}"
  fi
  rest=$p
  for (( i = 0; i < keep; i++ )); do
    [[ $rest == */* ]] || break
    tail=/${rest##*/}$tail
    rest=${rest%/*}
  done
  [[ $rest == */* ]] && p="…$tail"
  __flux_prompt_esc "$p"
  if (( EUID == 0 )); then
    ps+="$__fp_root$__fp_cap_l$__fp_root_bg$__fp_bold$REPLY$__fp_rst$__fp_root$__fp_cap_r$__fp_rst"
  else
    ps+="$__fp_dir$__fp_cap_l$__fp_dir_bg$__fp_bold$REPLY$__fp_rst$__fp_dir$__fp_cap_r$__fp_rst"
  fi

  [[ -n $__fp_have_git ]] && __flux_prompt_git

  local venv=${VIRTUAL_ENV:-${CONDA_DEFAULT_ENV-}}
  if [[ -n $venv ]]; then
    __flux_prompt_esc "${venv##*/}"
    ps+=" $__fp_sec$__fp_venv$REPLY$__fp_rst"
  fi

  local jl
  jl=$(jobs -p)
  if [[ -n $jl ]]; then
    local IFS=$'\n'
    set -- $jl
    ps+=" $__fp_ter$__fp_job$#$__fp_rst"
  fi

  if (( ec )); then
    local code=$ec sig
    (( ec > 128 )) && sig=$(kill -l $(( ec - 128 )) 2>/dev/null) && code=$sig
    ps+=" $__fp_err$__fp_fail $code$__fp_rst"
    ps+=" $__fp_err$__fp_bold$__fp_char$__fp_rst "
  else
    ps+=" $__fp_pri$__fp_bold$__fp_char$__fp_rst "
  fi

  PS1=$ps
  return $ec
}

PS2="$__fp_dim…$__fp_rst "
type -P git > /dev/null && __fp_have_git=1 || __fp_have_git=
# The venv's own prompt prefix would be thrown away anyway: the chip shows it.
export VIRTUAL_ENV_DISABLE_PROMPT=1

# Run first, so $? is still the status of the last command.
if [[ ${PROMPT_COMMAND@a} == *a* ]]; then
  [[ " ${PROMPT_COMMAND[*]} " == *' __flux_prompt '* ]] || PROMPT_COMMAND=(__flux_prompt "${PROMPT_COMMAND[@]}")
else
  case ";${PROMPT_COMMAND-};" in
    *';__flux_prompt;'*) ;;
    *) PROMPT_COMMAND="__flux_prompt${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
  esac
fi
