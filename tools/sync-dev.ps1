#!/usr/bin/env pwsh
# Fast-forwards every <Branch> of every <Repo> from upstream into the fork and the local clone.
# Fast-forward only: never rewrites history, never switches branch, never touches a feature branch.
param([string[]]$Repo = @('CIPP', 'Craft'), [string[]]$Branch = @('dev', 'main'))

$ErrorActionPreference = 'Stop'
function g { git -C $path @args; if ($LASTEXITCODE) { throw "git $($args -join ' ') failed" } }
$failed = $false

foreach ($r in $Repo) {
    $path = Join-Path $PSScriptRoot "..\$r"
    # one repo failing (offline, not cloned) must not stop the next
    try {
        # without its own .git, git walks up and syncs this workspace repo instead
        if (-not (Test-Path (Join-Path $path '.git'))) { throw 'not a git clone' }
        g fetch --quiet --multiple --prune origin upstream

        foreach ($b in $Branch) {
            try {
                # full ref names: a local branch called upstream/dev would win over the short one
                $up = g rev-parse --verify "refs/remotes/upstream/$b"
                $fork = g rev-parse --verify "refs/remotes/origin/$b"
                $local = git -C $path rev-parse --quiet --verify "refs/heads/$b"

                if ($fork -ne $up) {
                    git -C $path merge-base --is-ancestor $fork $up
                    if ($LASTEXITCODE) {
                        Write-Warning "$r origin/$b has commits upstream/$b lacks, fork not pushed"
                        $failed = $true
                    } else {
                        try { g push --quiet origin "${up}:refs/heads/$b" }
                        catch { Write-Warning "$r fork $b not pushed: $_"; $failed = $true }
                    }
                }

                if (-not $local) {
                    Write-Host "$r ${b}: no local branch, fork only ($($up.Substring(0, 9)))"
                    continue
                }
                if ($local -eq $up) {
                    Write-Host "$r ${b}: up to date at $($up.Substring(0, 9))"
                    continue
                }
                git -C $path merge-base --is-ancestor $local $up
                if ($LASTEXITCODE) { throw "it has commits upstream/$b lacks" }

                $count = g rev-list --count "$local..$up"
                # checked out: a real merge so the work tree follows (git refuses if local edits overlap).
                # not checked out: move the ref only, fetch refuses anything but a fast-forward.
                # asked here, not once per repo: the push above is slow enough for someone to switch branch.
                $checkedOut = (g branch --show-current) -ceq $b
                if ($checkedOut) { g merge --ff-only --quiet $up }
                else { g fetch --quiet . "refs/remotes/upstream/${b}:refs/heads/$b" }
                Write-Host "$r ${b}: +$count commits, now $($up.Substring(0, 9))"
                # '--' quoted: PowerShell swallows a bare one
                if ($checkedOut -and (g diff --name-only $local $up '--' frontend/yarn.lock)) {
                    Write-Warning 'frontend/yarn.lock changed: yarn install --frozen-lockfile (dev.ps1 does it on start)'
                }
            } catch {
                Write-Warning "$r local $b not fast-forwarded: $_"
                $failed = $true
            }
        }

        $current = g branch --show-current
        if ($current -and $current -notin $Branch) {
            $behind = g rev-list --count "HEAD..refs/remotes/upstream/$($Branch[0])"
            Write-Host "$r on $current, $behind commits behind upstream/$($Branch[0])"
        }
    } catch {
        Write-Warning "$r not synced: $_"
        $failed = $true
    }
}

if ($failed) { exit 1 }
