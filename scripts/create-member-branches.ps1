# RUN ONCE, in a cloned/initialized repository with origin and main already pushed.
# Creates develop and six member branches from the same baseline.
$ErrorActionPreference = 'Stop'

git remote get-url origin | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Set Git origin remote first.' }
git switch main
if ($LASTEXITCODE -ne 0) { throw 'No main branch.' }
git pull --ff-only origin main
if ($LASTEXITCODE -ne 0) { throw 'Could not update main.' }

git switch -c develop
if ($LASTEXITCODE -ne 0) { throw 'Develop branch already exists or cannot be created.' }
git push -u origin develop
if ($LASTEXITCODE -ne 0) { throw 'Could not push develop.' }

$branches = @(
  'member/01-door-backend',
  'member/02-garage-flutter-ai',
  'member/03-lighting-automation',
  'member/04-climate-analytics',
  'member/05-security-alerts',
  'member/06-monitoring-qa'
)
foreach ($branch in $branches) {
  git switch develop
  git switch -c $branch
  if ($LASTEXITCODE -ne 0) { throw "Cannot create $branch" }
  git push -u origin $branch
  if ($LASTEXITCODE -ne 0) { throw "Cannot push $branch" }
}
git switch develop
Write-Output 'Created develop and six member branches.'
