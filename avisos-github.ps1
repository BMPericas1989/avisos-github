Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[System.Windows.Forms.Application]::EnableVisualStyles()

$cfg = Get-Content (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json
$headers = @{
    Authorization = "Bearer $($cfg.token)"
    'User-Agent'  = 'avisos-github'
    Accept        = 'application/vnd.github+json'
}

# ============================================================
#  RECOLECTOR: todas las llamadas a la API van en un hilo aparte
#  para que la ventana nunca se quede colgada.
# ============================================================
# ============================================================
#  Idioma (config.json: "idioma": "es" | "en" | "auto")
# ============================================================
$idioma = $cfg.idioma
if ($idioma -ne 'es' -and $idioma -ne 'en') {
    $idioma = if ((Get-Culture).TwoLetterISOLanguageName -eq 'es') { 'es' } else { 'en' }
}
$dot = [string][char]0x00B7
$S = @{
    es = @{
        estMergeable = 'Mergeable'; estConflicto = 'Conflicto'; estMergeado = 'Mergeado'
        estChecks = 'Checks en curso'; estFallando = 'Checks fallando'; estRevision = 'Falta revision'
        estCerrado = 'Cerrado'; estBorrador = 'Borrador'; estCalculando = 'Calculando'; estCommit = 'Commit'
        titulo = 'Avisos GitHub'; cerrar = 'Cerrar'; abrir = 'Abrir'
        ahora = 'ahora'; haceMin = 'hace {0} min'; haceH = 'hace {0} h'; haceD = 'hace {0} d'
        por = 'por'; fallan = 'fallan'
        resumen = "{0} abiertos $dot {1} mergeables $dot {2} con conflicto"
        secAbiertos = 'PULL REQUESTS ABIERTOS ({0})'; secReciente = 'ACTIVIDAD RECIENTE'
        sinConf = 'Sin conflictos. Todo limpio.'; sinAct = 'Sin actividad todavia.'
        fTodos = 'Todos'; fPrs = 'Pull requests'; fConf = 'Conflictos'
        mAbrir = 'Abrir panel'; mSalir = 'Salir'
        tip = 'Avisos GitHub: {0} PR abiertos'; tipConf = ', {0} con conflicto'
        aConf = 'Ahora tiene conflictos'; aResuelto = 'Conflictos resueltos, listo para mergear'
        aListo = 'Listo para mergear'; aFalla = 'Checks fallando'
        mergeadoPor = 'Mergeado por {0}'; mergeado = 'Mergeado'; cerradoSin = 'Cerrado sin mergear'
        commitEn = 'Commit en {0} ({1}){2}'; prEn = 'Pull request #{0} en {1}'
        activo = 'Avisos GitHub activo'; vigilando = 'Vigilando {0} repositorio(s)'
    }
    en = @{
        estMergeable = 'Mergeable'; estConflicto = 'Conflict'; estMergeado = 'Merged'
        estChecks = 'Checks running'; estFallando = 'Checks failing'; estRevision = 'Needs review'
        estCerrado = 'Closed'; estBorrador = 'Draft'; estCalculando = 'Calculating'; estCommit = 'Commit'
        titulo = 'GitHub Alerts'; cerrar = 'Close'; abrir = 'Open'
        ahora = 'now'; haceMin = '{0} min ago'; haceH = '{0} h ago'; haceD = '{0} d ago'
        por = 'by'; fallan = 'failing'
        resumen = "{0} open $dot {1} mergeable $dot {2} with conflicts"
        secAbiertos = 'OPEN PULL REQUESTS ({0})'; secReciente = 'RECENT ACTIVITY'
        sinConf = 'No conflicts. All clean.'; sinAct = 'No activity yet.'
        fTodos = 'All'; fPrs = 'Pull requests'; fConf = 'Conflicts'
        mAbrir = 'Open panel'; mSalir = 'Exit'
        tip = 'GitHub Alerts: {0} open PRs'; tipConf = ', {0} with conflicts'
        aConf = 'Now has conflicts'; aResuelto = 'Conflicts resolved, ready to merge'
        aListo = 'Ready to merge'; aFalla = 'Checks failing'
        mergeadoPor = 'Merged by {0}'; mergeado = 'Merged'; cerradoSin = 'Closed without merging'
        commitEn = 'Commit in {0} ({1}){2}'; prEn = 'Pull request #{0} in {1}'
        activo = 'GitHub Alerts running'; vigilando = 'Watching {0} repositories'
    }
}
function L($k, [object[]]$a) {
    $t = $script:S[$script:idioma][$k]
    if ($a.Count -gt 0) { $t -f $a } else { $t }
}
$colector = {
    param($repos, $headers, $vistos, $seguidos, $incluirBots, $txtFallan)
    $ErrorActionPreference = 'Stop'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    function Api($ruta) {
        $u = if ($ruta -like 'http*') { $ruta } else { "https://api.github.com$ruta" }
        Invoke-RestMethod $u -Headers $headers
    }

    function ApiLista($ruta) {
        $x = Api $ruta
        foreach ($i in $x) { if ($i) { $i } }
    }

    # GitHub calcula "mergeable" de forma perezosa: si viene vacio, se reintenta
    function DetallePR($repo, $num) {
        $d = Api "/repos/$repo/pulls/$num"
        $t = 0
        while ($d.state -eq 'open' -and $null -eq $d.mergeable -and $t -lt 2) {
            Start-Sleep -Seconds 2
            $d = Api "/repos/$repo/pulls/$num"
            $t++
        }
        return $d
    }

    function Checks($repo, $sha) {
        $vacio = @{ txt = ''; ok = 0; fail = 0; run = 0 }
        try {
            $r = Api "/repos/$repo/commits/$sha/check-runs?per_page=50"
            $runs = @($r.check_runs | Where-Object { $_ })
            if ($runs.Count -eq 0) { return $vacio }
            $ok = 0; $fail = 0; $run = 0
            foreach ($c in $runs) {
                if ($c.status -ne 'completed') { $run++ }
                elseif ($c.conclusion -in 'success', 'neutral', 'skipped') { $ok++ }
                else { $fail++ }
            }
            $txt = "$ok/$($runs.Count) checks"
            if ($fail -gt 0) { $txt += " ($fail $txtFallan)" }
            return @{ txt = $txt; ok = $ok; fail = $fail; run = $run }
        } catch { return $vacio }
    }

    function EstadoPR($repo, $pr) {
        if ($pr.merged) { return @{ estado = 'mergeado'; ci = '' } }
        if ($pr.state -eq 'closed') { return @{ estado = 'cerrado'; ci = '' } }
        $ms = [string]$pr.mergeable_state
        if ($ms -eq 'dirty' -or $pr.mergeable -eq $false) { return @{ estado = 'conflicto'; ci = '' } }
        $ck = Checks $repo $pr.head.sha
        if ($pr.draft) { $e = 'borrador' }
        else {
            switch ($ms) {
                { $_ -in 'clean', 'has_hooks', 'behind' } { $e = 'mergeable' }
                'unstable' { $e = if ($ck.run -gt 0) { 'checks' } else { 'fallando' } }
                'blocked' { $e = if ($ck.fail -gt 0) { 'fallando' } elseif ($ck.run -gt 0) { 'checks' } else { 'revision' } }
                default { $e = 'calculando' }
            }
        }
        return @{ estado = $e; ci = $ck.txt }
    }

    foreach ($repo in $repos) {
        $r = @{ repo = $repo; ok = $false; ids = @(); nuevos = @(); abiertos = @(); finalizados = @(); error = '' }
        try {
            $ev = @(ApiLista "/repos/$repo/events?per_page=30")
            $r.ids = @($ev | ForEach-Object { [string]$_.id })

            $previos = $vistos[$repo]
            $semilla = ($null -eq $previos)
            if ($true) {
                $conocidos = @{}
                foreach ($i in @($previos)) { $conocidos[[string]$i] = $true }
                $nuevosEv = @($ev | Where-Object { -not $conocidos.ContainsKey([string]$_.id) } | Sort-Object { [datetime]$_.created_at })
                if ($semilla) { $nuevosEv = @($nuevosEv | Select-Object -Last 8) }
                foreach ($e in $nuevosEv) {
                    if (-not $incluirBots -and [string]$e.actor.login -like '*[[]bot[]]') { continue }
                    $n = @{ ev = $e; d = $null; est = ''; ci = ''; msg = ''; semilla = $semilla }
                    if ($e.type -eq 'PullRequestEvent' -and $e.payload.action -in 'opened', 'reopened', 'ready_for_review', 'closed') {
                        try {
                            $d = DetallePR $repo $e.payload.number
                            $x = EstadoPR $repo $d
                            $n.d = $d; $n.est = $x.estado; $n.ci = $x.ci
                        } catch {}
                    } elseif ($e.type -eq 'PushEvent') {
                        try { $n.msg = (Api "/repos/$repo/commits/$($e.payload.head)").commit.message.Split("`n")[0] } catch {}
                    }
                    $r.nuevos += , $n
                }
            }

            $lista = @(ApiLista "/repos/$repo/pulls?state=open&per_page=20&sort=updated&direction=desc")
            $abiertosNum = @{}
            foreach ($p in $lista) {
                if (-not $incluirBots -and $p.user.type -eq 'Bot') { continue }
                $abiertosNum[[int]$p.number] = $true
                $d = DetallePR $repo $p.number
                $x = EstadoPR $repo $d
                $r.abiertos += , @{ d = $d; est = $x.estado; ci = $x.ci }
            }
            foreach ($s in @($seguidos)) {
                if ($s.repo -eq $repo -and -not $abiertosNum.ContainsKey([int]$s.num)) {
                    $d = DetallePR $repo $s.num
                    $x = EstadoPR $repo $d
                    $r.finalizados += , @{ d = $d; est = $x.estado; ci = $x.ci }
                }
            }
            $r.ok = $true
        } catch { $r.error = $_.Exception.Message }
        $r
    }
}

# ============================================================
#  Estados, colores y datos
# ============================================================
function Col($r, $g, $b) { [System.Drawing.Color]::FromArgb($r, $g, $b) }
$script:est = @{
    mergeable  = @{ txt = (L 'estMergeable');  col = (Col 46 160 67) }
    conflicto  = @{ txt = (L 'estConflicto');  col = (Col 218 54 51) }
    mergeado   = @{ txt = (L 'estMergeado');   col = (Col 137 87 229) }
    checks     = @{ txt = (L 'estChecks');     col = (Col 201 148 30) }
    fallando   = @{ txt = (L 'estFallando');   col = (Col 219 109 40) }
    revision   = @{ txt = (L 'estRevision');   col = (Col 56 139 253) }
    cerrado    = @{ txt = (L 'estCerrado');    col = (Col 110 118 129) }
    borrador   = @{ txt = (L 'estBorrador');   col = (Col 110 118 129) }
    calculando = @{ txt = (L 'estCalculando'); col = (Col 110 118 129) }
    commit     = @{ txt = (L 'estCommit');     col = (Col 70 90 120) }
}
$script:prio = @{ conflicto = 0; fallando = 1; revision = 2; checks = 3; calculando = 4; borrador = 5; mergeable = 6 }

function EsFinal($e) { $e -eq 'mergeado' -or $e -eq 'cerrado' }
function ToDate($v) {
    if ($v -is [datetime]) { return $v.ToUniversalTime() }
    [datetime]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
}
function Fecha($v) { (ToDate $v).ToString('o') }
function Hace($v) {
    $m = ([datetime]::UtcNow - (ToDate $v)).TotalMinutes
    if ($m -lt 1) { L 'ahora' }
    elseif ($m -lt 60) { L 'haceMin' ([int]$m) }
    elseif ($m -lt 1440) { L 'haceH' ([int]($m / 60)) }
    else { L 'haceD' ([int]($m / 1440)) }
}

$rutaAct = Join-Path $PSScriptRoot 'actividad.json'
$script:items = New-Object System.Collections.ArrayList
try {
    $cargado = Get-Content $rutaAct -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
    # PowerShell 5.1 devuelve un array JSON como un unico objeto: se aplana
    foreach ($grupo in @($cargado)) {
        foreach ($o in @($grupo)) {
            if ($o -and $o.key -and $o.key -is [string]) {
                $h = @{}
                foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value }
                [void]$script:items.Add($h)
            }
        }
    }
} catch {}

function Guardar {
    try { ConvertTo-Json -InputObject @($script:items) -Depth 4 | Set-Content $rutaAct -Encoding utf8 } catch {}
}
function BuscarItem($key) {
    foreach ($i in $script:items) { if ($i.key -eq $key) { return $i } }
    return $null
}
function ItemDePR($repo, $d, $est, $ci) {
    @{
        key = "pr:$repo#$($d.number)"; tipo = 'pr'; repo = $repo; nombre = ($repo -split '/')[1]
        num = [int]$d.number; titulo = [string]$d.title; autor = [string]$d.user.login
        rama = [string]$d.head.ref; base = [string]$d.base.ref; hora = (Fecha $d.created_at)
        estado = $est; enlace = [string]$d.html_url; ci = $ci; avisado = $false; mergeadoPor = ''
    }
}
function Recortar {
    $otros = @($script:items | Where-Object { -not ($_.tipo -eq 'pr' -and -not (EsFinal $_.estado)) } |
        Sort-Object @{ Expression = { ToDate $_.hora }; Descending = $true })
    if ($otros.Count -gt 12) {
        foreach ($x in $otros[12..($otros.Count - 1)]) { $script:items.Remove($x) }
    }
}

# ============================================================
#  Icono de bandeja (color + contador de PRs abiertos)
# ============================================================
Add-Type -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool DestroyIcon(System.IntPtr h);' -Name Nat -Namespace Av -ErrorAction SilentlyContinue

$icon = New-Object System.Windows.Forms.NotifyIcon
$icon.Icon = [System.Drawing.SystemIcons]::Information
$icon.Text = 'Avisos GitHub'
$icon.Visible = $true
$script:iconoClave = ''
$script:hIcono = [IntPtr]::Zero

function ActualizarIcono {
    $ab = @($script:items | Where-Object { $_.tipo -eq 'pr' -and -not (EsFinal $_.estado) })
    $n = $ab.Count
    $conf = @($ab | Where-Object { $_.estado -eq 'conflicto' }).Count
    $pend = @($ab | Where-Object { $_.estado -in 'checks', 'fallando', 'revision', 'calculando' }).Count
    if ($n -eq 0) { $c = $script:est['cerrado'].col; $k = 'gris' }
    elseif ($conf -gt 0) { $c = $script:est['conflicto'].col; $k = 'rojo' }
    elseif ($pend -gt 0) { $c = $script:est['checks'].col; $k = 'ambar' }
    else { $c = $script:est['mergeable'].col; $k = 'verde' }

    $tip = L 'tip' $n
    if ($conf -gt 0) { $tip += L 'tipConf' $conf }
    $icon.Text = $tip.Substring(0, [math]::Min(62, $tip.Length))

    $clave = "$k-$n"
    if ($clave -eq $script:iconoClave) { return }
    $script:iconoClave = $clave

    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'AntiAliasGridFit'
    $g.FillEllipse((New-Object System.Drawing.SolidBrush $c), 1, 1, 30, 30)
    if ($n -gt 0) {
        $txt = if ($n -gt 9) { '9+' } else { "$n" }
        $f = New-Object System.Drawing.Font('Segoe UI', [single]19, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        $sf = New-Object System.Drawing.StringFormat
        $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
        $rect = New-Object System.Drawing.RectangleF(0, 1, 32, 31)
        $g.DrawString($txt, $f, [System.Drawing.Brushes]::White, $rect, $sf)
    }
    $g.Dispose()
    $h = $bmp.GetHicon()
    $icon.Icon = [System.Drawing.Icon]::FromHandle($h)
    if ($script:hIcono -ne [IntPtr]::Zero) { [void][Av.Nat]::DestroyIcon($script:hIcono) }
    $script:hIcono = $h
    $bmp.Dispose()
}

# ============================================================
#  Sonido sutil
# ============================================================
function NuevoSonido {
    $rate = 22050
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    $muestras = New-Object System.Collections.Generic.List[int16]
    foreach ($freq in 784, 1175) {
        $n = [int]($rate * 0.10)
        for ($i = 0; $i -lt $n; $i++) {
            $env = [math]::Sin([math]::PI * $i / $n)
            $v = 0.10 * $env * [math]::Sin(2 * [math]::PI * $freq * $i / $rate)
            $muestras.Add([int16]($v * 32767))
        }
    }
    $datos = $muestras.Count * 2
    $bw.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $bw.Write([int]($datos + 36))
    $bw.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $bw.Write([int]16)
    $bw.Write([int16]1); $bw.Write([int16]1); $bw.Write([int]$rate); $bw.Write([int]($rate * 2)); $bw.Write([int16]2); $bw.Write([int16]16)
    $bw.Write([Text.Encoding]::ASCII.GetBytes('data')); $bw.Write([int]$datos)
    foreach ($m in $muestras) { $bw.Write($m) }
    $bw.Flush(); $ms.Position = 0
    New-Object System.Media.SoundPlayer($ms)
}
$script:sonido = NuevoSonido

# ============================================================
#  Aviso emergente (se queda hasta que lo cierres)
# ============================================================
Add-Type -WarningAction SilentlyContinue -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
public class AvisoForm : System.Windows.Forms.Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    // Siempre encima pero sin robar el foco. La propiedad TopMost de WinForms
    // activa la ventana al mostrarla, por eso se usan los estilos de Windows.
    protected override System.Windows.Forms.CreateParams CreateParams {
        get {
            System.Windows.Forms.CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x08000000 | 0x00000008 | 0x00000080; // NOACTIVATE | TOPMOST | TOOLWINDOW
            return cp;
        }
    }
}
'@

$script:abiertos = New-Object System.Collections.ArrayList

function Reposicionar {
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $y = $wa.Bottom - 10
    foreach ($f in $script:abiertos) {
        $y -= $f.Height
        $f.Location = New-Object System.Drawing.Point(($wa.Right - $f.Width - 10), $y)
        $y -= 8
    }
}

function Avisar($titulo, $texto, $enlace, $estado = '') {
    if ($cfg.sonido -ne $false) { try { $script:sonido.Play() } catch {} }
    $f = New-Object AvisoForm
    $f.FormBorderStyle = 'None'
    $f.StartPosition = 'Manual'
    $f.ShowInTaskbar = $false
    $f.Size = New-Object System.Drawing.Size(380, 140)
    $f.BackColor = Col 30 34 42

    $tira = New-Object System.Windows.Forms.Panel
    $tira.Dock = 'Left'; $tira.Width = 6
    $tira.BackColor = if ($script:est[$estado]) { $script:est[$estado].col } else { Col 56 139 253 }

    $t = New-Object System.Windows.Forms.Label
    $t.Text = $titulo
    $t.ForeColor = [System.Drawing.Color]::White
    $t.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)
    $t.SetBounds(16, 10, 326, 24)

    $m = New-Object System.Windows.Forms.Label
    $m.Text = $texto
    $m.ForeColor = Col 210 214 222
    $m.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $m.SetBounds(16, 38, 354, 50)

    $x = New-Object System.Windows.Forms.Button
    $x.Text = [string][char]0x2715
    $x.FlatStyle = 'Flat'; $x.FlatAppearance.BorderSize = 0
    $x.ForeColor = [System.Drawing.Color]::White
    $x.SetBounds(346, 6, 28, 28)
    $x.Tag = $f
    $x.add_Click({ param($s, $e) $s.Tag.Close() })

    $cerrar = New-Object System.Windows.Forms.Button
    $cerrar.Text = L 'cerrar'
    $cerrar.FlatStyle = 'Flat'
    $cerrar.ForeColor = [System.Drawing.Color]::White
    $cerrar.SetBounds(284, 100, 84, 28)
    $cerrar.Tag = $f
    $cerrar.add_Click({ param($s, $e) $s.Tag.Close() })

    $f.Controls.AddRange(@($tira, $t, $m, $x, $cerrar))

    if ($enlace) {
        foreach ($c in @($t, $m, $f)) {
            $c.Cursor = [System.Windows.Forms.Cursors]::Hand
            $c.Tag = @($f, $enlace)
            $c.add_Click({ param($s, $e) Start-Process $s.Tag[1]; $s.Tag[0].Close() })
        }
        $abrir = New-Object System.Windows.Forms.Button
        $abrir.Text = L 'abrir'
        $abrir.FlatStyle = 'Flat'
        $abrir.ForeColor = [System.Drawing.Color]::White
        $abrir.BackColor = Col 35 134 54
        $abrir.SetBounds(190, 100, 84, 28)
        $abrir.Tag = @($f, $enlace)
        $abrir.add_Click({ param($s, $e) Start-Process $s.Tag[1]; $s.Tag[0].Close() })
        $f.Controls.Add($abrir)
    }

    $f.add_FormClosed({ param($s, $e) $script:abiertos.Remove($s); Reposicionar })
    [void]$script:abiertos.Add($f)
    Reposicionar
    $f.Show()
}

# ============================================================
#  Panel de actividad (tarjetas)
# ============================================================
$script:panel = $null
$script:filtro = 'todos'
$script:panelCerradoEn = [datetime]::MinValue
$pt = [string][char]0x00B7

function Tarjeta($it) {
    $e = $script:est[$it.estado]
    if (-not $e) { $e = $script:est['cerrado'] }
    $c = New-Object System.Windows.Forms.Panel
    $c.Size = New-Object System.Drawing.Size(410, 66)
    $c.BackColor = Col 38 43 52
    $c.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 6)
    $c.Cursor = [System.Windows.Forms.Cursors]::Hand

    $tira = New-Object System.Windows.Forms.Panel
    $tira.Dock = 'Left'; $tira.Width = 5; $tira.BackColor = $e.col

    $badge = New-Object System.Windows.Forms.Label
    $badge.Text = $e.txt
    $badge.BackColor = $e.col
    $badge.ForeColor = [System.Drawing.Color]::White
    $badge.Font = New-Object System.Drawing.Font('Segoe UI', 8, [System.Drawing.FontStyle]::Bold)
    $badge.TextAlign = 'MiddleCenter'
    $badge.SetBounds(298, 8, 104, 19)

    $t = New-Object System.Windows.Forms.Label
    $t.Text = if ($it.tipo -eq 'pr') { "#$($it.num)  $($it.titulo)" } else { [string]$it.titulo }
    $t.ForeColor = [System.Drawing.Color]::White
    $t.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $t.AutoEllipsis = $true
    $t.SetBounds(14, 7, 278, 20)

    $l1 = "$($it.nombre) $pt $($it.autor)"
    $l2 = "$($it.rama)"
    if ($it.tipo -eq 'pr' -and $it.base) { $l2 += " -> $($it.base)" }
    $l2 += " $pt $(Hace $it.hora)"
    if ($it.ci) { $l2 += " $pt $($it.ci)" }
    if ($it.estado -eq 'mergeado' -and $it.mergeadoPor) { $l2 += " $pt $(L 'por') $($it.mergeadoPor)" }
    $sub = New-Object System.Windows.Forms.Label
    $sub.Text = "$l1`n$l2"
    $sub.ForeColor = Col 150 158 170
    $sub.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $sub.AutoEllipsis = $true
    $sub.SetBounds(14, 29, 388, 34)

    $c.Controls.AddRange(@($tira, $badge, $t, $sub))
    foreach ($x in @($c, $tira, $badge, $t, $sub)) {
        $x.Tag = [string]$it.enlace
        $x.Cursor = [System.Windows.Forms.Cursors]::Hand
        $x.add_Click({ param($s, $ev) if ($s.Tag) { Start-Process $s.Tag } })
    }
    return $c
}

function Seccion($texto) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $texto
    $l.ForeColor = Col 125 133 144
    $l.Font = New-Object System.Drawing.Font('Segoe UI', 8, [System.Drawing.FontStyle]::Bold)
    $l.Size = New-Object System.Drawing.Size(410, 22)
    $l.TextAlign = 'BottomLeft'
    $l.Margin = New-Object System.Windows.Forms.Padding(0, 4, 0, 4)
    return $l
}

function ConstruirPanel {
    $p = $script:panel
    if (-not $p -or $p.IsDisposed) { return }
    $lista = $script:lista
    $lista.SuspendLayout()
    foreach ($c in @($lista.Controls)) { $lista.Controls.Remove($c); $c.Dispose() }

    $todosAb = @($script:items | Where-Object { $_.tipo -eq 'pr' -and -not (EsFinal $_.estado) })
    $abiertos = @($todosAb | Sort-Object @{ Expression = { $script:prio[$_.estado] } }, @{ Expression = { ToDate $_.hora }; Descending = $true })
    $otros = @($script:items | Where-Object { -not ($_.tipo -eq 'pr' -and -not (EsFinal $_.estado)) } |
        Sort-Object @{ Expression = { ToDate $_.hora }; Descending = $true })

    $nConf = @($todosAb | Where-Object { $_.estado -eq 'conflicto' }).Count
    $nOk = @($todosAb | Where-Object { $_.estado -eq 'mergeable' }).Count
    $script:lblResumen.Text = L 'resumen' ($todosAb.Count),$nOk,$nConf

    switch ($script:filtro) {
        'prs' { $otros = @($otros | Where-Object { $_.tipo -eq 'pr' }) }
        'conflictos' { $abiertos = @($abiertos | Where-Object { $_.estado -eq 'conflicto' }); $otros = @() }
    }

    if ($abiertos.Count -gt 0) {
        $lista.Controls.Add((Seccion (L 'secAbiertos' $abiertos.Count)))
        foreach ($it in $abiertos) { $lista.Controls.Add((Tarjeta $it)) }
    }
    if ($otros.Count -gt 0) {
        $lista.Controls.Add((Seccion (L 'secReciente')))
        foreach ($it in $otros) { $lista.Controls.Add((Tarjeta $it)) }
    }
    if ($abiertos.Count -eq 0 -and $otros.Count -eq 0) {
        $v = Seccion $(if ($script:filtro -eq 'conflictos') { L 'sinConf' } else { L 'sinAct' })
        $lista.Controls.Add($v)
    }
    foreach ($b in $script:botonesFiltro) {
        $b.BackColor = if ($b.Tag -eq $script:filtro) { Col 56 139 253 } else { Col 48 54 64 }
    }
    $lista.ResumeLayout()
}

function AbrirPanel {
    if ($script:panel -and -not $script:panel.IsDisposed) { $script:panel.Close(); return }
    if (([datetime]::Now - $script:panelCerradoEn).TotalMilliseconds -lt 400) { return }

    $p = New-Object System.Windows.Forms.Form
    $p.FormBorderStyle = 'None'
    $p.StartPosition = 'Manual'
    $p.TopMost = $true
    $p.ShowInTaskbar = $false
    $p.Size = New-Object System.Drawing.Size(446, 580)
    $p.BackColor = Col 70 76 88
    $p.Padding = New-Object System.Windows.Forms.Padding(1)

    $in = New-Object System.Windows.Forms.Panel
    $in.Dock = 'Fill'; $in.BackColor = Col 22 27 34
    $p.Controls.Add($in)

    $titulo = New-Object System.Windows.Forms.Label
    $titulo.Text = L 'titulo'
    $titulo.ForeColor = [System.Drawing.Color]::White
    $titulo.Font = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold)
    $titulo.SetBounds(14, 10, 300, 26)

    $script:lblResumen = New-Object System.Windows.Forms.Label
    $script:lblResumen.ForeColor = Col 150 158 170
    $script:lblResumen.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $script:lblResumen.SetBounds(14, 36, 400, 20)

    $x = New-Object System.Windows.Forms.Button
    $x.Text = [string][char]0x2715
    $x.FlatStyle = 'Flat'; $x.FlatAppearance.BorderSize = 0
    $x.ForeColor = [System.Drawing.Color]::White
    $x.SetBounds(404, 6, 32, 30)
    $x.Tag = $p
    $x.add_Click({ param($s, $e) $s.Tag.Close() })

    $script:botonesFiltro = @()
    $bx = 14
    foreach ($def in @(@('todos', (L 'fTodos')), @('prs', (L 'fPrs')), @('conflictos', (L 'fConf')))) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $def[1]; $b.Tag = $def[0]
        $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
        $b.ForeColor = [System.Drawing.Color]::White
        $b.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
        $b.SetBounds($bx, 62, 100, 26)
        $b.add_Click({ param($s, $e) $script:filtro = $s.Tag; ConstruirPanel })
        $bx += 106
        $script:botonesFiltro += $b
    }

    $script:lista = New-Object System.Windows.Forms.FlowLayoutPanel
    $script:lista.FlowDirection = 'TopDown'
    $script:lista.WrapContents = $false
    $script:lista.AutoScroll = $true
    $script:lista.SetBounds(0, 96, 444, 482)
    $script:lista.Padding = New-Object System.Windows.Forms.Padding(14, 0, 0, 8)
    $script:lista.add_MouseEnter({ param($s, $e) $s.Focus() })

    $in.Controls.AddRange(@($titulo, $script:lblResumen, $x))
    $in.Controls.AddRange($script:botonesFiltro)
    $in.Controls.Add($script:lista)

    $p.add_Deactivate({ if ($script:panel) { $script:panel.Close() } })
    $p.add_FormClosed({ $script:panelCerradoEn = [datetime]::Now; $script:panel = $null })

    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $p.Location = New-Object System.Drawing.Point(($wa.Right - $p.Width - 10), ($wa.Bottom - $p.Height - 10))
    $script:panel = $p
    ConstruirPanel
    $p.Show()
    $p.Activate()
}

# ============================================================
#  Menu del icono (clic derecho) y clic izquierdo = panel
# ============================================================
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$mAbrir = $menu.Items.Add((L 'mAbrir'))
$mAbrir.add_Click({ AbrirPanel })
[void]$menu.Items.Add('-')
$salir = $menu.Items.Add((L 'mSalir'))
$salir.add_Click({ $icon.Visible = $false; [System.Windows.Forms.Application]::Exit() })
$icon.ContextMenuStrip = $menu
$icon.add_MouseClick({ param($s, $e) if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { AbrirPanel } })

# ============================================================
#  Aplicar resultados del recolector (hilo de la ventana)
# ============================================================
$script:lastId = @{}

function AplicarPR($repo, $d, $est, $ci, $silencioso) {
    $key = "pr:$repo#$($d.number)"
    $it = BuscarItem $key
    if (-not $it) {
        [void]$script:items.Add((ItemDePR $repo $d $est $ci))
        return
    }
    $antes = $it.estado
    $it.estado = $est; $it.ci = $ci
    $it.titulo = [string]$d.title; $it.enlace = [string]$d.html_url
    if (EsFinal $est) {
        $fin = if ($d.merged_at) { $d.merged_at } else { $d.closed_at }
        if ($fin) { $it.hora = Fecha $fin }
        if ($d.merged_by) { $it.mergeadoPor = [string]$d.merged_by.login }
    }
    if ($antes -eq $est -or $silencioso) { return }

    $msg = $null
    switch ($est) {
        'conflicto' { $msg = L 'aConf' }
        'mergeable' {
            if ($antes -eq 'conflicto') { $msg = L 'aResuelto' }
            elseif ($antes -ne 'calculando') { $msg = L 'aListo' }
        }
        'fallando' { $msg = L 'aFalla' }
        'mergeado' { $msg = if ($it.mergeadoPor) { L 'mergeadoPor' $it.mergeadoPor } else { L 'mergeado' } }
        'cerrado' { $msg = L 'cerradoSin' }
    }
    if ($msg) { Avisar "PR #$($d.number) - $($it.nombre)" "$msg`n$($it.titulo)" $it.enlace $est }
}

function AplicarEvento($repo, $n) {
    $e = $n.ev
    $nombre = ($repo -split '/')[1]
    $ignorado = $cfg.ignorarUsuarios -contains $e.actor.login
    $silencio = $ignorado -or $n.semilla

    if ($e.type -eq 'PushEvent') {
        if ($ignorado) { return }
        $sha = [string]$e.payload.head
        if (BuscarItem "c:$sha") { return }
        $rama = $e.payload.ref -replace '^refs/heads/', ''
        $enlace = "https://github.com/$repo/commit/$sha"
        $extra = ''
        foreach ($i in $script:items) {
            if ($i.tipo -eq 'pr' -and $i.repo -eq $repo -and $i.rama -eq $rama -and -not (EsFinal $i.estado)) {
                $enlace = $i.enlace; $extra = " (PR #$($i.num))"; break
            }
        }
        [void]$script:items.Add(@{
            key = "c:$sha"; tipo = 'commit'; repo = $repo; nombre = $nombre; num = 0
            titulo = [string]$n.msg; autor = [string]$e.actor.login; rama = $rama; base = ''
            hora = (Fecha $e.created_at); estado = 'commit'; enlace = $enlace; ci = ''; avisado = $true; mergeadoPor = ''
        })
        if (-not $silencio) { Avisar (L 'commitEn' $nombre,$rama,$extra) "$($e.actor.login): $($n.msg)" $enlace 'commit' }
        return
    }

    if ($e.type -eq 'PullRequestEvent' -and $n.d) {
        $d = $n.d
        $key = "pr:$repo#$($d.number)"
        $it = BuscarItem $key
        if ($e.payload.action -eq 'closed') {
            if ($it -and (EsFinal $it.estado)) { return }
            if (-not $it) { $it = ItemDePR $repo $d $n.est ''; [void]$script:items.Add($it) }
            $it.estado = $n.est; $it.ci = ''
            $fin = if ($d.merged_at) { $d.merged_at } else { $d.closed_at }
            if ($fin) { $it.hora = Fecha $fin }
            if ($d.merged_by) { $it.mergeadoPor = [string]$d.merged_by.login }
            $it.avisado = $true
            if (-not $silencio) {
                $m = if ($n.est -eq 'mergeado') { if ($it.mergeadoPor) { L 'mergeadoPor' $it.mergeadoPor } else { L 'mergeado' } } else { L 'cerradoSin' }
                Avisar "PR #$($d.number) - $nombre" "$m`n$($d.title)" $d.html_url $n.est
            }
        } else {
            if (-not $it) { $it = ItemDePR $repo $d $n.est $n.ci; [void]$script:items.Add($it) }
            else { $it.estado = $n.est; $it.ci = $n.ci }
            if (-not $it.avisado) {
                $it.avisado = $true
                if (-not $silencio) { Avisar (L 'prEn' $d.number,$nombre) "$($e.actor.login): $($d.title)" $d.html_url $n.est }
            }
        }
    }
}

function Procesar($resultados) {
    foreach ($r in $resultados) {
        if (-not $r.ok) { continue }
        $primera = -not $script:lastId.ContainsKey($r.repo)
        $script:lastId[$r.repo] = @($r.ids)
        foreach ($n in @($r.nuevos)) { AplicarEvento $r.repo $n }
        foreach ($a in @($r.abiertos)) { AplicarPR $r.repo $a.d $a.est $a.ci $primera }
        foreach ($a in @($r.finalizados)) { AplicarPR $r.repo $a.d $a.est $a.ci $primera }
    }
    Recortar
    Guardar
    ActualizarIcono
    ConstruirPanel
}

# ============================================================
#  Bucle: lanza el recolector en segundo plano y recoge el resultado
# ============================================================
$script:ps = $null
$script:asyncRes = $null

function IniciarRecoleccion {
    if ($script:ps) { return }
    $vistos = @{}
    foreach ($k in $script:lastId.Keys) { $vistos[$k] = $script:lastId[$k] }
    $seguidos = @($script:items | Where-Object { $_.tipo -eq 'pr' -and -not (EsFinal $_.estado) } |
        ForEach-Object { @{ repo = $_.repo; num = $_.num } })
    $ps = [powershell]::Create()
    [void]$ps.AddScript($colector.ToString()).AddArgument(@($cfg.repos)).AddArgument($headers).AddArgument($vistos).AddArgument($seguidos).AddArgument($cfg.incluirBots -eq $true).AddArgument((L 'fallan'))
    $script:ps = $ps
    $script:asyncRes = $ps.BeginInvoke()
}

$sondeo = New-Object System.Windows.Forms.Timer
$sondeo.Interval = 500
$sondeo.add_Tick({
    if ($script:ps -and $script:asyncRes.IsCompleted) {
        $ps = $script:ps; $ar = $script:asyncRes
        $script:ps = $null; $script:asyncRes = $null
        try { $res = $ps.EndInvoke($ar); Procesar $res } catch {}
        $ps.Dispose()
    }
})

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = [int]$cfg.segundos * 1000
$timer.add_Tick({ IniciarRecoleccion })

ActualizarIcono
IniciarRecoleccion
$sondeo.Start()
$timer.Start()
$icon.BalloonTipTitle = L 'activo'
$icon.BalloonTipText = L 'vigilando' $cfg.repos.Count
$icon.ShowBalloonTip(5000)
[System.Windows.Forms.Application]::Run()



