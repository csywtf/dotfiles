get_parent_branch() {
  # https://stackoverflow.com/questions/28666357/how-to-get-default-git-branch
  # This doesn't seem to work anymore
  # git symbolic-ref refs/remotes/origin/HEAD | sed 's@^refs/remotes/origin/@@'

  local showOrigin=$(git remote show origin)
  if [[ $showOrigin == *"HEAD branch"* ]]; then
    echo $showOrigin | sed -n '/HEAD branch/s/.*: //p'
  elif [[ $(git branch --list develop 2>/dev/null) && $(git branch --show-current 2>/dev/null) != "develop" ]]; then
    echo "develop"
  else
    echo "main"
  fi
}

concat () (
    IFS=' '
    printf '%s\n' "$*"
)

cm() {
  git commit -m "$( concat "$@" )"
}

cma() {
  git add .
  cm $@
}

cms() {
  cm $@
  sync
}

cmp() {
  cm $@
  git push
}

cmas() {
  cma $@
  sync
}

cmap() {
  cma $@
  git push
}

status() {
  local origin=$(git remote get-url --push origin 2>/dev/null)
  if [[ -n $origin ]]; then
    echo "🌐 Origin:\t$origin"
  else
    echo "🌐 Origin:\tNone"
  fi

  local upstream=$(git remote get-url --push upstream 2>/dev/null)
  if [[ -n $upstream ]]; then
    echo "🌐 Upstream:\t$upstream"
  else
    echo "🌐 Upstream:\tNone"
  fi

  git status
}

is-bare-repo() {
  git worktree list 2>/dev/null | grep -q "(bare)"
}

git-config-get() {
  # Try to get the value from the local repo, if it doesn't exist go up the directory tree checking .gitconfig files
  # until the one in the home directory is reached
  local key=$1
  local value=$(git config --local $key 2>/dev/null)

  if [[ -z $value ]]; then
    local dir=$(pwd)
    # Hacky little do-while loop to go up the directory tree until the home directory is reached
    while
      value=$(git config --file $dir/.gitconfig $key 2>/dev/null)
      if [[ -n $value ]]; then
        echo $value
        break
      fi
      [[ $dir != $HOME ]]
    do dir=$(dirname $dir); done
  fi
}

# Setup a bare worktree based clone
# Based on Morgan Cugerone's blog post about bare worktree cloned
# https://morgan.cugerone.com/blog/workarounds-to-git-worktree-using-bare-repository-and-cannot-fetch-remote-branches/
clone() {
  if [[ -z $1 ]]; then
    echo "❌ Please provide a repo to clone, if it does not start with git@ it will try to find the provider based on nearest .gitconfig"
    return
  fi

  local url=$1
  if [[ $url != git@* ]]; then
    local provider=$(git-config-get git-working.clone.defaultProvider)
    if [[ -z $provider ]]; then
      echo "❌ No default provider set, please provide a repo starting with git@"
      return
    fi
    url="git@$provider:$url"
  fi

  if [[ $url != *.git ]]; then
    url="$url.git"
  fi

  local dir=${${url##*:}##*/}
  
  echo "🚀 Cloning $url into $dir"
  mkdir -p $dir
  git clone --bare $url $dir/.bare
  echo "gitdir: ./.bare" > $dir/.git
  
  
  echo "🚀 Connecting bare repo to remote"
  cd $dir
  git config --file ./.bare/config remote.origin.fetch "+refs/heads/*:refs/remotes/origin/*"
  
  echo "🚀 Fetching all branches"
  git fetch origin

  echo "🚀 Creating worktree for main branch"
  local mainBranch=$(get_parent_branch)
  git worktree add $mainBranch
}

hackf() {
  if [[ -z $1 ]]; then
    echo "Please provide a feature name"
    return
  fi

  local wasStashed=false

  if [[ -n $(git status --porcelain) ]]; then
    # Ask if we should continue
    read -qs "REPLY?🤖 You have changes in the working tree, should I stash? (y/n) "

    echo $REPLY
    echo

    if [[ $REPLY != "y" ]]; then
      echo "🤖 Aborted, please clean the working tree and try again"
      return
    fi

    echo "🤖 Stashing changes"
    wasStashed=true
    stash
  fi

  local newBranchName=${1:l}

  # Get pull request template if it exists
  local pullRequestBody=""
  if [[ -f ./.github/PULL_REQUEST_TEMPLATE.md ]]; then
    pullRequestBody=$(<./.github/PULL_REQUEST_TEMPLATE.md)
  fi

  # If it starts with a word (can include dashes) and a /, remove the word and /, and set a variable with the word
  local changeType=""
  if [[ $newBranchName =~ "^[a-z\-]+\/" ]]; then
    changeType=${(*M)newBranchName##[a-z\-]##}
    newBranchName=${(*)newBranchName##[a-z\-]##\/}
  fi

  # If it starts with "us" and numbers followed by a dash, remove the "us" and numbers, and set a variable with the dashes replaced with spaces
  local userStoryId=""
  local pullRequestName=$newBranchName
  if [[ $newBranchName =~ ^us[0-9]+- ]]; then
    userStoryId=${(*UM)newBranchName##us[0-9]##}
    pullRequestName=${(*)newBranchName##us[0-9]##-}

    if [[ -n $pullRequestBody ]]; then
      pullRequestBody=${pullRequestBody//\[UserStory\]\(LINK\)/\[${userStoryId}\]\(https:\/\/rally1.rallydev.com\/#\/359622440228\/search?keywords=${userStoryId}\)}
    fi
  fi

  pullRequestName=${pullRequestName//-/ }
  
  if [[ -n $changeType ]]; then
    pullRequestName="$changeType: $pullRequestName"
  else
    pullRequestName=${(C)pullRequestName:0:1}${pullRequestName:1}
  fi

  if [[ -n $changeType ]]; then
    echo "🤖 Change Type: $changeType"
  fi
  echo "🤖 New Branch: $newBranchName"
  echo "🤖 Pull Request Name: $pullRequestName"

  if [[ -n $pullRequestBody ]]; then
    echo "🤖 Pull Request Body:\n\n$pullRequestBody"
  fi

  echo ""

  # Ask if we should continue
  read -qs "REPLY?🤖 Continue? (y/n) "

  echo $REPLY
  echo

  if [[ $REPLY != "y" ]]; then
    echo "🤖 Aborted"
    return
  fi

  echo "🤖 git town hack $newBranchName"
  git town hack $newBranchName
  echo "🤖 git commit --allow-empty -m \"Begin work on $newBranchName\""
  git commit --allow-empty -m "Begin work on $newBranchName"
  echo "🤖 git town sync"
  git town sync
  if [[ -n $pullRequestBody ]]; then
    echo "🤖 gh pr create --title=\"$pullRequestName\" --assignee @me --draft --body=[...]"
    gh pr create --title="$pullRequestName" --assignee @me --draft --body="$pullRequestBody"
  else
    echo "🤖 gh pr create --title=\"$pullRequestName\" --assignee @me"
    gh pr create --title="$pullRequestName" --assignee @me
  fi

  if [[ $wasStashed == true ]]; then
    echo "🤖 git stash pop"
    git stash pop
  fi

  echo "\n✨ Done! Happy coding!"
}
