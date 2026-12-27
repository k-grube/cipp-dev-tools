#!/usr/bin/env pwsh
# Fast-forwards <Branch> from upstream into the fork and the local clone.
# Fast-forward only: never rewrites history, never switches branch, never touches a feature branch.
param([string]$Repo = 'CIPP', [string]$Branch = 'dev')

$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot "..\$Repo"
function g { git -C $path @args; if ($LASTEXITCODE) { throw "git $($args -join ' ') failed" } }

g fetch --quiet --multiple --prune origin upstream
$up = g rev-parse "upstream/$Branch"
$fork = g rev-parse "origin/$Branch"
$local = g rev-parse $Branch
$current = g branch --show-current
$failed = $false

if ($fork -ne $up) {
    git -C $path merge-base --is-ancestor $fork $up
    if ($LASTEXITCODE) {
        Write-Warning "origin/$Branch has commits upstream/$Branch lacks, fork not pushed"
        $failed = $true
    } else {
        g push --quiet origin "refs/remotes/upstream/${Branch}:refs/heads/$Branch"
    }
}

if ($local -ne $up) {
    $count = g rev-list --count "$local..$up"
    try {
        # checked out: a real merge so the work tree follows (git refuses if local edits overlap).
        # not checked out: move the ref only, fetch refuses anything but a fast-forward.
        if ($current -eq $Branch) { g merge --ff-only --quiet "upstream/$Branch" }
        else { g fetch --quiet . "refs/remotes/upstream/${Branch}:refs/heads/$Branch" }
        Write-Host "$Repo ${Branch}: +$count commits, now $($up.Substring(0, 9))"
        if (g diff --name-only $local $up -- frontend/yarn.lock) {
            Write-Warning 'frontend/yarn.lock changed: yarn install --frozen-lockfile (dev.ps1 does it on start)'
        }
    } catch {
        Write-Warning "local $Branch not fast-forwarded: $_"
        $failed = $true
    }
} else {
    Write-Host "$Repo ${Branch}: up to date at $($up.Substring(0, 9))"
}

if ($current -and $current -ne $Branch) {
    $behind = g rev-list --count "HEAD..upstream/$Branch"
    Write-Host "on $current, $behind commits behind upstream/$Branch"
}

if ($failed) { exit 1 }
