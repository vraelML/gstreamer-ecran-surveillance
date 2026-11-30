param([switch]$Verifier)

$ErrorActionPreference = 'Stop'
$image = 'gst-surveillance-codespaces'
$montage = "type=bind,source=$PSScriptRoot,target=/projet"

function Lire-Docker {
    $ErrorActionPreference = 'Continue'
    $type = & docker info --format '{{.OSType}}' 2>$null
    if ($LASTEXITCODE -eq 0) { return $type }
}

try {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw 'Docker Desktop est introuvable. Veuillez telecharger et installer Docker Desktop (https://www.docker.com/products/docker-desktop/), puis relancer ce script.'
    }
    $typeDocker = Lire-Docker
    if (-not $typeDocker) {
        Write-Host 'Demarrage de Docker Desktop...'
        & docker desktop start --detach
        if ($LASTEXITCODE -ne 0) { throw 'Impossible de demarrer Docker Desktop. Veuillez ouvrir Docker Desktop manuellement puis relancer ce script.' }

        for ($essai = 0; $essai -lt 45 -and -not $typeDocker; $essai++) {
            Start-Sleep -Seconds 2
            $typeDocker = Lire-Docker
        }
    }
    if ($typeDocker -ne 'linux') {
        throw 'Docker Desktop doit etre demarre en mode conteneurs Linux.'
    }

    $imageLocale = & docker image ls --quiet $image
    if (-not $imageLocale) {
        if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not (Get-Command npx.cmd -ErrorAction SilentlyContinue)) {
            throw 'Node.js est introuvable. Veuillez telecharger et installer Node.js (https://nodejs.org/) pour construire le devcontainer au premier lancement, puis relancer ce script.'
        }
        Write-Host 'Preparation du conteneur GStreamer (premier lancement)...'
        & npx.cmd --yes '@devcontainers/cli' build --workspace-folder $PSScriptRoot --image-name $image
        if ($LASTEXITCODE -ne 0) { throw 'La construction du conteneur a echoue.' }
    }

    if ($Verifier) {
        & docker run --rm --init --mount $montage -w /projet $image bash -lc './scripts/verify.sh'
        exit $LASTEXITCODE
    }

    $optionsConteneur = @(
        'run', '--rm', '--detach', '--init', '--publish', '127.0.0.1::6080',
        '--mount', $montage, '-w', '/projet', '-e', 'DISPLAY=:1',
        '--entrypoint', '/usr/local/share/desktop-init.sh', $image, 'sleep', 'infinity'
    )
    $conteneur = & docker @optionsConteneur
    if ($LASTEXITCODE -ne 0) { throw 'Le conteneur ne demarre pas.' }

    try {
        $port = & docker port $conteneur '6080/tcp'
        if ($port -notmatch '^127\.0\.0\.1:\d+$') { throw 'Le port du bureau virtuel est introuvable.' }
        $adresseBureau = "http://$port/vnc.html"
        $bureauPret = $false
        for ($essai = 0; $essai -lt 20 -and -not $bureauPret; $essai++) {
            try {
                $null = Invoke-WebRequest -Uri $adresseBureau -UseBasicParsing -TimeoutSec 2
                $bureauPret = $true
            } catch {
                Start-Sleep -Milliseconds 500
            }
        }
        if (-not $bureauPret) { throw 'Le bureau virtuel ne repond pas.' }

        Write-Host "Bureau virtuel - $adresseBureau"
        Write-Host 'Clique sur Connect et saisis le mot de passe vscode.'
        Start-Process "$($adresseBureau)?autoconnect=true&resize=scale"

        $commande = 'set -e; ./scripts/build.sh; ./scripts/receiver.sh & sleep 1; ./scripts/sender.sh'
        & docker exec $conteneur bash -lc $commande
        if ($LASTEXITCODE -ne 0) { throw 'La demo GStreamer a echoue.' }

        Write-Host "Video enregistree dans $PSScriptRoot\artifacts."
    } finally {
        & docker stop --time 3 $conteneur | Out-Null
    }
} catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
