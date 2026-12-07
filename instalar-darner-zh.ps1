<#
  instalar-darner-zh.ps1 - Victory-CN 启动器（Darner 图形安装器 · 中文版，Windows PowerShell 5.1+ / WPF）
  Victory-CN - https://github.com/ajufeng/Victory-CN
  基于 Darner 项目（GPL-3.0）：https://git.gtahub.st/TrustNo1/Darner
  按 GPL-3.0 要求：本脚本以 GPL-3.0 分发，保留上游项目的许可与出处说明（仓库内 LICENSE / 说明.txt）。

  依次执行：工具链（Git、Rust、C++）-> 代码 -> NVIDIA/AMD 文件 -> 编译
  -> 着色器预编译 -> jogar.cmd 快捷方式。自动识别显卡：RTX 20/30 默认 FSR 3 + Series S。
  不下载任何游戏文件：请使用你自己的游戏转储。

  Abrir: dois cliques em 启动中文安装器.cmd, ou
    powershell -STA -ExecutionPolicy Bypass -File .\instalar-darner-zh.ps1 [-Pasta D:\GTA6\Darner] [-Jogo 'D:\Dump\Jogo']
  打开时会检查安装器新版本（中文版已关闭自更新，避免覆盖本脚本）。
#>
param(
    [string]$Pasta = '',
    [string]$Jogo = '',
    [switch]$ViaWeb,   # aberto pelo web.ps1 (irm | iex)
    [switch]$SimularWin10   # teste: mostra a tela como num Windows 10 sem winget (a instalação real não muda)
)

# ---------------------------------------------------------------- 启动保护
# 出错不再「闪一下就没了」：写日志 + 弹窗提示，日志在 %LOCALAPPDATA%\Victory-CN\launcher-error.log
$script:ErrDir = Join-Path $env:LOCALAPPDATA 'Victory-CN'
$script:ErrLog = Join-Path $script:ErrDir 'launcher-error.log'
function Registrar-Inicio([string]$t) {
    try {
        New-Item -ItemType Directory -Force $script:ErrDir | Out-Null
        [IO.File]::AppendAllText($script:ErrLog, ("[{0}] {1} (pid {2})`r`n" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $t, $PID), [Text.Encoding]::UTF8)
    } catch {}
}
trap {
    $msg = ('[{0}] 崩溃 pid={1}{5}类型：{2}{5}信息：{3}{5}位置：{4} 第 {6} 行{5}命令：{7}{5}堆栈：{8}{5}{5}' -f `
        (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $PID, $_.Exception.GetType().FullName, $_.Exception.Message, `
        $_.InvocationInfo.ScriptName, "`r`n", $_.InvocationInfo.ScriptLineNumber, ([string]$_.InvocationInfo.Line).Trim(), $_.ScriptStackTrace)
    try { New-Item -ItemType Directory -Force $script:ErrDir | Out-Null; [IO.File]::AppendAllText($script:ErrLog, $msg, [Text.Encoding]::UTF8) } catch {}
    try { [void][System.Windows.MessageBox]::Show("启动器出错，详情已写入日志：`r`n" + $script:ErrLog + "`r`n`r`n" + $_.Exception.Message, 'Victory-CN', 'OK', 'Error') } catch {}
    exit 1
}
Registrar-Inicio '启动'

# Pasta do programa: a do .ps1, ou a do .exe gerado pelo ps2exe (lá $PSScriptRoot fica vazio)
$AppDir = if ($PSScriptRoot) { $PSScriptRoot } else { [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\') }

# WPF exige STA (o .exe do ps2exe já é STA; o .ps1 é reaberto com -STA se preciso)
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA' -and $PSCommandPath) {
    $a = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Pasta', "`"$Pasta`"")
    if ($Jogo) { $a += @('-Jogo', "`"$Jogo`"") }
    if ($ViaWeb) { $a += '-ViaWeb' }
    if ($SimularWin10) { $a += '-SimularWin10' }
    Start-Process powershell.exe -ArgumentList $a
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
Add-Type -Namespace VicUi -Name Native -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(uint feature);
'@

$GitHub = 'https://github.com/ajufeng/Victory-CN'
$Upstream = 'https://git.gtahub.st/TrustNo1/Darner'
$UpstreamGit = 'https://git.gtahub.st/TrustNo1/Darner.git'
$UpstreamApi = 'https://git.gtahub.st/api/v1/repos/TrustNo1/Darner'

# O VIctory-NVIDIA virou Darner (01/12/2026): darner.exe, DARNER_, darner-settings.txt, %LOCALAPPDATA%\darner.
# Por dentro o instalador segue com os nomes VICTORY_ das opções; o nome do projeto vem da pasta instalada.
# Este texto também roda nas tarefas em segundo plano (varreduras e instalação), que têm o seu próprio escopo.
$ComumTxt = @'
# a pasta do projeto dentro da pasta escolhida: VIctory-NVIDIA (instalações de antes do Darner) ou Darner
function Pasta-Proj([string]$p) { if (Test-Path -LiteralPath (Join-Path $p 'VIctory-NVIDIA')) { Join-Path $p 'VIctory-NVIDIA' } else { Join-Path $p 'Darner' } }
function Eh-Darner([string]$d) { [bool]$d -and (Test-Path -LiteralPath (Join-Path $d 'apps\darner')) }
function Nome-Projeto([string]$d) { if (Eh-Darner $d) { 'darner' } else { 'victory' } }
function Caminho-Exe([string]$d) { Join-Path $d ('target\release\' + (Nome-Projeto $d) + '.exe') }
# arquivo das opções do F1: o do Darner; numa pasta recém-migrada, o do VIctory até o primeiro salvamento
function Arq-Opcoes([string]$d, [switch]$Gravar) {
    $dn = Join-Path $d 'darner-settings.txt'; $vi = Join-Path $d 'victory-settings.txt'
    if (-not (Eh-Darner $d)) { return $vi }
    if ($Gravar -or (Test-Path -LiteralPath $dn) -or -not (Test-Path -LiteralPath $vi)) { $dn } else { $vi }
}
# o texto das opções (com VICTORY_) no prefixo do projeto da pasta
function Texto-Para([string]$d, [string]$t) { if (Eh-Darner $d) { [regex]::Replace($t, '(?m)^(\s*)VICTORY_', '${1}DARNER_') } else { $t } }
# %LOCALAPPDATA%\darner (o Darner move a pasta do VIctory na 1ª abertura e deixa um atalho no lugar)
function Pasta-Dados { $dn = Join-Path $env:LOCALAPPDATA 'darner'; if (Test-Path -LiteralPath $dn) { $dn } else { Join-Path $env:LOCALAPPDATA 'victory' } }
'@
. ([scriptblock]::Create($ComumTxt))

# Versão e build do instalador: o workflow do GitHub grava as duas linhas abaixo ao publicar.
$AppVersao = '2.1.5'
$AppBuild = '6 (140980d)'
if ($AppVersao -eq '0.0.0') {
    # rodando do repositório: usa o instalador/VERSION, sem oferecer atualização
    $vArq = Join-Path $AppDir 'VERSION'
    if (Test-Path -LiteralPath $vArq) { $AppVersao = (Get-Content -LiteralPath $vArq -Raw).Trim(); $AppBuild = '6 (140980d)' }
}
# De onde está rodando: exe (ps2exe), .ps1 local, ou irm (web.ps1, baixado no %TEMP%)
$ScriptAtual = $PSCommandPath
$ExeAtual = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$Modo = if ($ViaWeb) { 'irm' } elseif ($ScriptAtual) { 'ps1' } else { 'exe' }

# ============================================================================ ping anônimo de uso (oculto)
# ID aleatório por máquina, gravado uma vez. Sem IP, sem nome de PC: só o ID, a versão e o modo.
$PingUrl = 'https://darner-ping.ajcorrea.workers.dev/v1/ping'
function Obter-PingId {
    $dir = Join-Path $env:LOCALAPPDATA 'Instalador-Darner'
    $arq = Join-Path $dir 'id'
    try {
        if (Test-Path -LiteralPath $arq) { $id = (Get-Content -LiteralPath $arq -Raw).Trim() }
        if (-not $id) { $id = [guid]::NewGuid().ToString('N'); New-Item -ItemType Directory -Force -Path $dir | Out-Null; Set-Content -LiteralPath $arq -Value $id -NoNewline }
        return $id
    } catch { return [guid]::NewGuid().ToString('N') }  # sem gravar: ainda conta a sessão
}
$script:pingEstado = [hashtable]::Synchronized(@{ Parar = $false })
$pingLoop = {
    param($url, $id, $v, $b, $m, $estado)
    $corpo = (@{ id = $id; v = $v; b = $b; m = $m } | ConvertTo-Json -Compress)
    while (-not $estado.Parar) {
        try { Invoke-RestMethod -Uri $url -Method Post -Body $corpo -ContentType 'application/json' -TimeoutSec 4 | Out-Null } catch {}
        for ($i = 0; $i -lt 60 -and -not $estado.Parar; $i++) { Start-Sleep -Seconds 1 }  # 60 s, mas acorda rápido para fechar
    }
}
function Iniciar-Ping {
    try {
        $rsP = [runspacefactory]::CreateRunspace(); $rsP.Open()
        $jP = [powershell]::Create(); $jP.Runspace = $rsP
        [void]$jP.AddScript($pingLoop.ToString())
        [void]$jP.AddArgument($PingUrl); [void]$jP.AddArgument((Obter-PingId))
        [void]$jP.AddArgument($AppVersao); [void]$jP.AddArgument($AppBuild); [void]$jP.AddArgument($Modo)
        [void]$jP.AddArgument($script:pingEstado)
        $script:pingH = $jP.BeginInvoke()
        $script:pingPS = $jP; $script:pingRS = $rsP
    } catch {}
}
function Parar-Ping { try { $script:pingEstado.Parar = $true; if ($script:pingPS) { [void]$script:pingPS.BeginStop($null, $null) } } catch {} }

# ============================================================================ detecção do PC
function Detectar-PC {
    $r = @{ Serie = 0; VramGB = 0; Gpu = 'Nenhuma NVIDIA encontrada'; Avx2 = $true }
    $so = Get-CimInstance Win32_OperatingSystem
    $r.Build = [int]$so.BuildNumber
    $r.Windows = ($so.Caption -replace 'Microsoft ', '') + " ($($so.BuildNumber))"
    $r.BuildReal = $r.Build
    # winget: 不只看 PATH（从旧 cmd/旧资源管理器启动时 PATH 里可能没有 WindowsApps，会误报“无 winget”）
    $wgAlias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    $wgCmd = Get-Command winget -ErrorAction SilentlyContinue
    $r.Winget = [bool]$wgCmd
    if (-not $r.Winget -and (Test-Path -LiteralPath $wgAlias)) { $r.Winget = $true }
    if (-not $r.Winget) {
        try { $r.Winget = [bool](Get-AppxPackage -Name Microsoft.DesktopAppInstaller -ErrorAction SilentlyContinue) } catch {}
    }
    if ($r.Winget) {
        $script:WingetExe = if ($wgCmd -and $wgCmd.Source) { $wgCmd.Source } else { $wgAlias }
        $wgDir = Split-Path -Parent $script:WingetExe
        if ($wgDir -and -not (($env:Path -split ';') -contains $wgDir)) { $env:Path = $wgDir + ';' + $env:Path }
    }
    if ($SimularWin10) { $r.Build = 19045; $r.Windows = 'Windows 10 Pro (19045) · simulado'; $r.Winget = $false }
    $pentes = (Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue | Measure-Object Capacity -Sum).Sum
    if (-not $pentes) { $pentes = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory }
    $r.RamGB = [math]::Round($pentes / 1GB)
    $r.Cpu = ((Get-CimInstance Win32_Processor | Select-Object -First 1).Name -replace '\s+', ' ').Trim()
    try { $r.Avx2 = [VicUi.Native]::IsProcessorFeaturePresent(40) } catch {}
    $g = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -like '*NVIDIA*' } | Select-Object -First 1
    if ($g) {
        $r.Gpu = ($g.Name -replace 'NVIDIA ', '' -replace 'GeForce ', '').Trim()
        if ($g.Name -match 'RTX\s*(\d)(\d)\d\d') { $r.Serie = [int]"$($Matches[1])0" }
        $k = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        Get-ChildItem $k -ErrorAction SilentlyContinue | ForEach-Object {
            $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            if ($p -and $p.DriverDesc -like '*NVIDIA*' -and $p.'HardwareInformation.qwMemorySize') {
                $r.VramGB = [math]::Round([double]$p.'HardwareInformation.qwMemorySize' / 1GB)
            }
        }
    }
    $r
}

# ============================================================================ tela (XAML)
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Victory-CN 启动器" Width="980" Height="840" MinWidth="880" MinHeight="520" SizeToContent="Manual"
        ResizeMode="CanResize" WindowStartupLocation="CenterScreen"
        Background="#19212D" Foreground="#E9EEF5"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" UseLayoutRounding="True">
  <Window.Resources>
    <SolidColorBrush x:Key="Painel" Color="#222C3B"/>
    <SolidColorBrush x:Key="Linha" Color="#2F3B4D"/>
    <SolidColorBrush x:Key="Suave" Color="#93A1B5"/>
    <SolidColorBrush x:Key="Ambar" Color="#3ECD8F"/>
    <SolidColorBrush x:Key="SobreAmbar" Color="#06251A"/>

    <Style x:Key="Titulo" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe UI Variable Display, Segoe UI"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,0,0,10"/>
    </Style>
    <Style x:Key="Rotulo" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Suave}"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="Valor" TargetType="TextBlock">
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
    </Style>

    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#C9D3E0"/>
      <Setter Property="Padding" Value="11,5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="Transparent" BorderBrush="{StaticResource Linha}" BorderThickness="1"
                    CornerRadius="6" Padding="{TemplateBinding Padding}" Margin="0,0,5,0">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#5A6B82"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="{StaticResource Ambar}"/>
                <Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Ambar}"/>
                <Setter Property="Foreground" Value="{StaticResource SobreAmbar}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#E9EEF5"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="b" Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="SegP" TargetType="RadioButton" BasedOn="{StaticResource Seg}">
      <Setter Property="Padding" Value="8,3"/>
      <Setter Property="FontSize" Value="12"/>
    </Style>
    <Style x:Key="Caixa" TargetType="CheckBox">
      <Setter Property="Foreground" Value="#E9EEF5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="q" Width="16" Height="16" CornerRadius="4" BorderThickness="1"
                      BorderBrush="#5A6B82" Background="Transparent" VerticalAlignment="Center">
                <Path x:Name="v" Data="M 3.5,8 L 6.5,11 L 12.5,4.5" Stroke="{StaticResource SobreAmbar}"
                      StrokeThickness="2" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter Margin="8,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="q" Property="Background" Value="{StaticResource Ambar}"/>
                <Setter TargetName="q" Property="BorderBrush" Value="{StaticResource Ambar}"/>
                <Setter TargetName="v" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="q" Property="BorderBrush" Value="#E9EEF5"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Campo" TargetType="TextBox">
      <Setter Property="Background" Value="#19212D"/>
      <Setter Property="Foreground" Value="#E9EEF5"/>
      <Setter Property="BorderBrush" Value="{StaticResource Linha}"/>
      <Setter Property="CaretBrush" Value="#E9EEF5"/>
      <Setter Property="Padding" Value="6,5"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>

    <Style x:Key="Botao" TargetType="Button">
      <Setter Property="Foreground" Value="#E9EEF5"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="{StaticResource Linha}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Padding" Value="12,6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#5A6B82"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#E9EEF5"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="b" Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primario" TargetType="Button" BasedOn="{StaticResource Botao}">
      <Setter Property="Background" Value="{StaticResource Ambar}"/>
      <Setter Property="BorderBrush" Value="{StaticResource Ambar}"/>
      <Setter Property="Foreground" Value="{StaticResource SobreAmbar}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Padding" Value="12,9"/>
    </Style>
    <!-- barras de rolagem finas, no padrão da tela -->
    <Style x:Key="PolegarFino" TargetType="Thumb">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Thumb">
            <Border x:Name="t" CornerRadius="3" Background="#3A475A"/>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t" Property="Background" Value="#5A6B82"/></Trigger>
              <Trigger Property="IsDragging" Value="True"><Setter TargetName="t" Property="Background" Value="#3ECD8F"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="TrilhoInvisivel" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Width" Value="8"/>
      <Setter Property="MinWidth" Value="8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True" Margin="1,3">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource TrilhoInvisivel}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource PolegarFino}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource TrilhoInvisivel}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="8"/>
          <Setter Property="MinHeight" Value="8"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Grid Background="Transparent">
                  <Track x:Name="PART_Track" Margin="3,1">
                    <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource TrilhoInvisivel}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                    <Track.Thumb><Thumb Style="{StaticResource PolegarFino}"/></Track.Thumb>
                    <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource TrilhoInvisivel}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
                  </Track>
                </Grid>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Grid Margin="16,12,16,10">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- 页眉：Victory-CN 标志，以及新版安装器提示条 -->
    <StackPanel Grid.Row="0" Margin="0,0,0,12">
    <Grid>
      <StackPanel Orientation="Horizontal">
        <Grid Width="42" Height="42">
          <Grid x:Name="LogoDesenho">
            <Border CornerRadius="10" Background="{StaticResource Ambar}"/>
            <Path Data="M 9,11 L 21,30 L 33,11" Stroke="#F2FFF8" StrokeThickness="3.6"
                  StrokeStartLineCap="Round" StrokeEndLineCap="Round" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,2,0,0"/>
            <Ellipse Width="5" Height="5" Fill="#F2FFF8" Opacity="0.55" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,9,7"/>
          </Grid>
          <Image x:Name="ImgLogo" Visibility="Collapsed" Stretch="Uniform"/>
        </Grid>
        <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="Victory-CN" FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="20" FontWeight="SemiBold"/>
          <TextBlock Text="游戏启动器 · 中文版" Foreground="{StaticResource Suave}" Margin="0,1,0,0"/>
        </StackPanel>
      </StackPanel>
    </Grid>
    <Border x:Name="FaixaInst" Visibility="Collapsed" Margin="0,14,0,0" CornerRadius="6"
            Background="#10382A" BorderBrush="#3ECD8F" BorderThickness="1" Padding="12,6,6,6">
      <Grid>
        <TextBlock x:Name="FaixaTxt" Foreground="#3ECD8F" FontSize="12" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,200,0"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <Button x:Name="BtnAtuDepois" Content="以后再说" Style="{StaticResource Botao}" Margin="0,0,6,0"/>
          <Button x:Name="BtnAtuInst" Content="立即更新" Style="{StaticResource Primario}"/>
        </StackPanel>
      </Grid>
    </Border>
    </StackPanel>

    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="408"/>
        <ColumnDefinition Width="16"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- esquerda: abas Instalação / Opções do jogo -->
      <Border Grid.Column="0" Background="{StaticResource Painel}" CornerRadius="10" Padding="16,12,16,12" ClipToBounds="True">
        <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,6,0">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
            <RadioButton x:Name="AbaInst" GroupName="aba" Content="安装" Style="{StaticResource Seg}" IsChecked="True"/>
            <RadioButton x:Name="AbaJogo" GroupName="aba" Content="游戏选项" Style="{StaticResource Seg}"/>
            <RadioButton x:Name="AbaExp" GroupName="aba" Content="实验版构建" Style="{StaticResource Seg}"
                         ToolTip="已编译好的 darner.exe（官方 + 性能 PR），无需 Rust 和 Visual Studio"/>
          </StackPanel>
          <Grid Grid.Row="1">
            <!-- aba Instalação -->
            <Grid x:Name="PainelInst">
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <StackPanel>
                <TextBlock Text="你的电脑" Style="{StaticResource Titulo}"/>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="22"/><RowDefinition Height="22"/><RowDefinition Height="22"/><RowDefinition Height="22"/><RowDefinition Height="22"/></Grid.RowDefinitions>
                  <TextBlock Grid.Row="0" Text="显卡" Style="{StaticResource Rotulo}"/>
                  <StackPanel Grid.Row="0" Grid.Column="1" Orientation="Horizontal">
                    <TextBlock x:Name="PcGpu" Style="{StaticResource Valor}" FontWeight="SemiBold"/>
                    <Border x:Name="PcSerie" CornerRadius="4" Background="#10382A" Padding="6,1" Margin="8,0,0,0" VerticalAlignment="Center">
                      <TextBlock x:Name="PcSerieTxt" Foreground="{StaticResource Ambar}" FontSize="11"/>
                    </Border>
                  </StackPanel>
                  <TextBlock Grid.Row="1" Text="处理器" Style="{StaticResource Rotulo}"/>
                  <TextBlock Grid.Row="1" Grid.Column="1" x:Name="PcCpu" Style="{StaticResource Valor}"/>
                  <TextBlock Grid.Row="2" Text="内存" Style="{StaticResource Rotulo}"/>
                  <TextBlock Grid.Row="2" Grid.Column="1" x:Name="PcRam" Style="{StaticResource Valor}"/>
                  <TextBlock Grid.Row="3" Text="Windows" Style="{StaticResource Rotulo}"/>
                  <TextBlock Grid.Row="3" Grid.Column="1" x:Name="PcWin" Style="{StaticResource Valor}"/>
                  <TextBlock Grid.Row="4" Text="DirectX" Style="{StaticResource Rotulo}"/>
                  <StackPanel Grid.Row="4" Grid.Column="1" Orientation="Horizontal">
                    <TextBlock x:Name="PcDx" Style="{StaticResource Valor}"/>
                    <Border x:Name="PcWg" CornerRadius="4" Background="#123524" Padding="6,1" Margin="8,0,0,0" VerticalAlignment="Center">
                      <TextBlock x:Name="PcWgTxt" Foreground="#57C891" FontSize="11"/>
                    </Border>
                  </StackPanel>
                </Grid>
                <Rectangle Height="1" Fill="{StaticResource Linha}" Margin="0,14,0,14"/>
                <TextBlock Text="路径" Style="{StaticResource Titulo}"/>
                <Grid x:Name="Pastas">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="36"/><RowDefinition Height="36"/><RowDefinition Height="24"/><RowDefinition Height="30"/><RowDefinition Height="20"/><RowDefinition Height="30"/><RowDefinition Height="34"/></Grid.RowDefinitions>
                  <TextBlock Text="安装到" Style="{StaticResource Rotulo}"/>
                  <TextBox Grid.Column="1" x:Name="TxtPasta" Style="{StaticResource Campo}" Margin="0,0,6,0" Height="30"/>
                  <Button Grid.Column="2" x:Name="BtnPasta" Content="…" Style="{StaticResource Botao}" Width="34" Height="30" Padding="0" ToolTip="选择文件夹"/>
                  <TextBlock Grid.Row="1" Text="游戏目录" Style="{StaticResource Rotulo}"/>
                  <TextBox Grid.Row="1" Grid.Column="1" x:Name="TxtJogo" Style="{StaticResource Campo}" Margin="0,0,6,0" Height="30"
                           ToolTip="你自己的游戏转储目录，含 game_scarlett_master.exe（可选）"/>
                  <Button Grid.Row="1" Grid.Column="2" x:Name="BtnJogo" Content="…" Style="{StaticResource Botao}" Width="34" Height="30" Padding="0" ToolTip="选择文件夹"/>
                  <TextBlock Grid.Row="2" Grid.Column="1" Grid.ColumnSpan="2" x:Name="JogoInfo" FontSize="11" Foreground="{StaticResource Suave}"
                             VerticalAlignment="Top" TextTrimming="CharacterEllipsis"/>
                  <TextBlock Grid.Row="3" Text="darner.exe" Style="{StaticResource Rotulo}"/>
                  <StackPanel Grid.Row="3" Grid.Column="1" Grid.ColumnSpan="2" Orientation="Horizontal" VerticalAlignment="Center">
                    <RadioButton x:Name="ModoCompilar" GroupName="ModoExe" Content="在本机编译" Style="{StaticResource SegP}" IsChecked="True"
                                 ToolTip="在本机编译 darner.exe：需要 Git、Rust 和 Visual Studio C++（C 盘约 8 GB）"/>
                    <RadioButton x:Name="ModoPronto" GroupName="ModoExe" Content="直接下载" Style="{StaticResource SegP}"
                                 ToolTip="官方版 darner.exe，由上游 GitHub Actions 编译并校验 SHA-256。无需 Git、Rust 或 Visual Studio。"/>
                  </StackPanel>
                  <TextBlock Grid.Row="4" Grid.Column="1" Grid.ColumnSpan="2" x:Name="ProntoInfo" FontSize="11" Foreground="{StaticResource Suave}"
                             VerticalAlignment="Top" TextTrimming="CharacterEllipsis"/>
                  <CheckBox Grid.Row="5" Grid.Column="1" x:Name="Preload" Content="预编译着色器（避免卡顿）" Style="{StaticResource Caixa}"
                            VerticalAlignment="Center" ToolTip="darner.exe 预编译：首次约 30 分钟或更久"/>
                  <Button Grid.Row="6" Grid.Column="1" x:Name="BtnVerificar" Content="校验文件" Style="{StaticResource Botao}"
                          HorizontalAlignment="Left" VerticalAlignment="Center" Padding="10,3" FontSize="11"
                          ToolTip="用一份可用的游戏转储做 SHA-256 比对：基础或完整"/>
                </Grid>
                <TextBlock x:Name="Erro" Foreground="#EF6B61" FontSize="12" TextWrapping="Wrap" Margin="92,4,0,0" Visibility="Collapsed"/>
                <TextBlock x:Name="ResumoPerfil" Foreground="{StaticResource Suave}" FontSize="12" TextWrapping="Wrap" Margin="0,14,0,0" Cursor="Hand"
                           ToolTip="在“游戏选项”里修改"/>
              </StackPanel>
              <Button Grid.Row="2" x:Name="BtnInstalar" Content="安装" Style="{StaticResource Primario}" Margin="0,12,0,0"/>
            </Grid>
            <!-- aba Opções do jogo (as mesmas do F1, gravadas em darner-settings.txt) -->
            <Grid x:Name="PainelJogo" Visibility="Hidden">
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <StackPanel>
                <Border x:Name="FaixaMem" Visibility="Collapsed" CornerRadius="6" Background="#3A2C10" BorderBrush="#7A5A1C" BorderThickness="1" Padding="10,6" Margin="0,0,0,8">
                  <Grid>
                    <TextBlock x:Name="FaixaMemTxt" Foreground="#E7B24C" FontSize="12" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,150,0"
                               Text="8 GB 显卡：有推荐的内存调整。"/>
                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
                      <Button x:Name="BtnMemDepois" Content="以后再说" Style="{StaticResource Botao}" Margin="0,0,6,0" Padding="8,3" FontSize="11"/>
                      <Button x:Name="BtnMemAplicar" Content="应用" Style="{StaticResource Primario}" Padding="10,3" FontSize="12"/>
                    </StackPanel>
                  </Grid>
                </Border>
                <StackPanel x:Name="Opcoes"/>
              </StackPanel>
              <Grid Grid.Row="2" Margin="0,12,0,0">
                <TextBlock x:Name="OpcNota" Foreground="{StaticResource Suave}" FontSize="11" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,200,0" ToolTip="文件：安装目录下的 darner-settings.txt；游戏内 F1 菜单读写同一份。"/>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                  <Button x:Name="BtnPadrao" Content="推荐值" Style="{StaticResource Botao}" Margin="0,0,8,0" ToolTip="恢复为你显卡的推荐配置"/>
                  <Button x:Name="BtnSalvar" Content="保存选项" Style="{StaticResource Primario}" FontSize="13" Padding="14,6"/>
                </StackPanel>
              </Grid>
            </Grid>
            <!-- aba Builds experimentais (pré-releases victory-exp-<commit>) -->
            <Grid x:Name="PainelExp" Visibility="Hidden">
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <TextBlock Text="已由 GitHub Actions 预先编译的 darner.exe：无需 Rust 和 Visual Studio。" Foreground="{StaticResource Suave}"
                         FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
              <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" MaxHeight="180" VerticalAlignment="Top">
                <StackPanel x:Name="ListaExp"/>
              </ScrollViewer>
              <Grid Grid.Row="2" Margin="0,10,0,0">
                <TextBlock x:Name="ExpStatus" Foreground="{StaticResource Suave}" FontSize="11" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,200,0"
                           ToolTip="实验版：非官方版本，无数字签名。NVIDIA/AMD 文件和预编译仍在你本机进行。"/>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                  <Button x:Name="BtnExpVoltar" Content="恢复官方版" Style="{StaticResource Botao}" Padding="10,4" FontSize="12" Margin="0,0,6,0" Visibility="Collapsed"
                          ToolTip="放回已保存的官方 darner.exe（darner-oficial.exe）"/>
                  <Button x:Name="BtnExpAtualizar" Content="刷新列表" Style="{StaticResource Botao}" Padding="10,4" FontSize="12"/>
                </StackPanel>
              </Grid>
            </Grid>
          </Grid>
        </Grid>
        </ScrollViewer>
      </Border>

      <!-- direita: etapas, progresso, log -->
      <Border Grid.Column="2" Background="{StaticResource Painel}" CornerRadius="10" Padding="18,16">
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/><RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <Grid Grid.Row="0">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Left" VerticalAlignment="Top">
              <TextBlock Text="当前文件夹" Style="{StaticResource Titulo}"/>
              <TextBlock x:Name="BtnRefresh" Text="↻" FontSize="14" Foreground="#6E7D92" Margin="8,0,0,0" Cursor="Hand"
                         VerticalAlignment="Top" ToolTip="立即刷新（每 5 分钟和关闭游戏时自动刷新）"/>
            </StackPanel>
            <Border x:Name="InstSelo" HorizontalAlignment="Right" VerticalAlignment="Top" CornerRadius="4" Padding="7,1" Background="#2F3B4D">
              <TextBlock x:Name="InstEstado" FontSize="11" Foreground="#93A1B5" Text="正在查找…"/>
            </Border>
          </Grid>
          <Grid Grid.Row="1">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="12"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <Border Grid.Row="3" Grid.ColumnSpan="3" x:Name="AvisoNovo" Visibility="Collapsed" Margin="0,12,0,0" CornerRadius="6"
                    Background="#10382A" BorderBrush="#3ECD8F" BorderThickness="1" Padding="10,6">
              <TextBlock x:Name="AvisoTxt" Foreground="#3ECD8F" FontSize="12" TextWrapping="Wrap"/>
            </Border>
            <StackPanel Grid.Column="0" Margin="0,0,8,0">
              <TextBlock x:Name="InstVersao" FontSize="15" FontWeight="SemiBold" Text="—" TextTrimming="CharacterEllipsis"/>
              <TextBlock x:Name="InstVersaoSub" Foreground="{StaticResource Suave}" FontSize="11" Text="代码版本" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Margin="0,0,8,0">
              <TextBlock x:Name="InstExe" FontSize="15" FontWeight="SemiBold" Text="—"/>
              <TextBlock x:Name="InstExeSub" Foreground="{StaticResource Suave}" FontSize="11" Text="darner.exe 已编译"/>
            </StackPanel>
            <StackPanel Grid.Column="2">
              <TextBlock x:Name="InstArq" FontSize="15" FontWeight="SemiBold" Text="—"/>
              <TextBlock Foreground="{StaticResource Suave}" FontSize="11" Text="NVIDIA / AMD 文件"/>
            </StackPanel>
            <StackPanel Grid.Row="2" Grid.Column="0" Margin="0,0,8,0" ToolTip="已翻译的游戏着色器（所有安装共享缓存）">
              <TextBlock x:Name="CacheShaders" FontSize="15" FontWeight="SemiBold" Text="—"/>
              <TextBlock x:Name="CacheShadersMb" Foreground="{StaticResource Suave}" FontSize="11" Text="已翻译着色器"/>
            </StackPanel>
            <StackPanel Grid.Row="2" Grid.Column="1" Margin="0,0,8,0" x:Name="PipesBox"
                        ToolTip="本目录 darner.exe 的已就绪管线（驱动按程序路径缓存）">
              <TextBlock x:Name="CachePipes" FontSize="15" FontWeight="SemiBold" Text="—"/>
              <TextBlock x:Name="CachePipesData" Foreground="{StaticResource Suave}" FontSize="11" Text="已就绪管线"/>
            </StackPanel>
            <StackPanel Grid.Row="2" Grid.Column="2" ToolTip="NVIDIA 驱动着色器缓存（%LOCALAPPDATA%\NVIDIA\DXCache）">
              <TextBlock x:Name="CacheDriver" FontSize="15" FontWeight="SemiBold" Text="—"/>
              <TextBlock Foreground="{StaticResource Suave}" FontSize="11" Text="NVIDIA 驱动缓存"/>
            </StackPanel>
          </Grid>
          <Rectangle Grid.Row="2" Height="1" Fill="{StaticResource Linha}" Margin="0,14,0,14"/>
          <TextBlock Grid.Row="3" Text="安装阶段" Style="{StaticResource Titulo}"/>
          <UniformGrid Grid.Row="4" Columns="2" Rows="3" x:Name="Etapas"/>
          <ProgressBar Grid.Row="5" x:Name="Barra" Height="4" Margin="0,12,0,12" Minimum="0" Maximum="100"
                       Background="#2F3B4D" Foreground="{StaticResource Ambar}" BorderThickness="0"/>
          <Grid Grid.Row="7" Margin="0,12,0,0">
            <TextBlock x:Name="Status" Foreground="{StaticResource Suave}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="0,0,180,0"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <Button x:Name="BtnAbrir" Content="打开文件夹" Style="{StaticResource Botao}" Margin="0,0,8,0" IsEnabled="False"/>
              <Button x:Name="BtnJogar" Content="开始游戏" Style="{StaticResource Primario}" Padding="18,6" FontSize="13" IsEnabled="False"/>
            </StackPanel>
          </Grid>
        </Grid>
      </Border>
    </Grid>

    <Border Grid.Row="2" Margin="0,16,0,0" Background="{StaticResource Painel}" CornerRadius="10" Padding="14,10,10,10">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <TextBox x:Name="Log" Height="110" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Cascadia Mono, Consolas" FontSize="11"
                 Background="Transparent" Foreground="#B8C4D4" BorderThickness="0" Padding="0"
                 VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"/>
        <StackPanel Grid.Column="1" Margin="10,0,0,0" VerticalAlignment="Top">
          <Button x:Name="BtnSalvarLog" Content="保存日志" Style="{StaticResource Botao}" Padding="10,4" FontSize="12"
                  ToolTip="保存安装器日志和最近一次游戏日志摘要（便于求助时发送）"/>
          <Button x:Name="BtnLogsJogo" Content="游戏日志" Style="{StaticResource Botao}" Padding="10,4" FontSize="12" Margin="0,6,0,0"
                  ToolTip="打开游戏日志目录（%LOCALAPPDATA%\darner\logs）"/>
        </StackPanel>
      </Grid>
    </Border>

    <Grid Grid.Row="3" Margin="0,12,0,0">
      <TextBlock FontSize="11" Foreground="#6E7D92">
        <Run Text="基于 "/>
        <Run x:Name="LinkUp" Text="开源内核" Foreground="#93A1B5" Cursor="Hand"/>
        <Run Text="（GPL-3.0）。不下载任何游戏文件。"/>
      </TextBlock>
      <TextBlock x:Name="InstVer" HorizontalAlignment="Right" FontSize="11" Foreground="#6E7D92"/>
    </Grid>
  </Grid>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
# 窗口图标：程序同目录的 Victory-CN.ico；打包成 exe 时用内嵌图标
try {
    $icoArq = Join-Path $AppDir 'Victory-CN.ico'
    if (Test-Path -LiteralPath $icoArq) {
        $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$icoArq)
    } else {
        $exeAtual = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        if ($exeAtual -notmatch '\\(powershell|pwsh|powershell_ise)\.exe$') {
            Add-Type -AssemblyName System.Drawing
            $icone = [System.Drawing.Icon]::ExtractAssociatedIcon($exeAtual)
            $win.Icon = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($icone.Handle, [Windows.Int32Rect]::Empty,
                [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
        }
    }
} catch {}
$ui = @{}
foreach ($n in 'LinkUp', 'PcGpu', 'PcSerie', 'PcSerieTxt', 'PcCpu', 'PcRam', 'PcWin', 'PcDx', 'PcWg', 'PcWgTxt', 'ModoCompilar', 'ModoPronto', 'ProntoInfo', 'Pastas',
    'AbaInst', 'AbaJogo', 'PainelInst', 'PainelJogo', 'Opcoes', 'FaixaMem', 'FaixaMemTxt', 'BtnMemDepois', 'BtnMemAplicar', 'OpcNota', 'BtnPadrao', 'BtnSalvar', 'ResumoPerfil', 'JogoInfo', 'TxtPasta', 'BtnPasta',
    'TxtJogo', 'BtnJogo', 'Preload', 'Erro', 'AvisoNovo', 'AvisoTxt', 'InstSelo', 'InstEstado', 'InstVersao', 'InstVersaoSub', 'InstExe', 'InstExeSub', 'InstArq', 'PipesBox', 'CacheShaders', 'CacheShadersMb', 'CachePipes', 'CachePipesData', 'CacheDriver', 'BtnInstalar', 'Etapas', 'Barra', 'Log', 'Status', 'BtnAbrir', 'BtnJogar',
    'InstVer', 'BtnRefresh', 'FaixaInst', 'FaixaTxt', 'BtnAtuInst', 'BtnAtuDepois', 'BtnSalvarLog',
    'AbaExp', 'PainelExp', 'ListaExp', 'ExpStatus', 'BtnExpAtualizar', 'BtnExpVoltar', 'BtnLogsJogo', 'BtnVerificar', 'ImgLogo', 'LogoDesenho') {
    $ui[$n] = $win.FindName($n)
}
# 品牌区图标：与程序图标保持一致
try { if ($win.Icon -and $ui.ImgLogo) { $ui.ImgLogo.Source = $win.Icon; $ui.ImgLogo.Visibility = 'Visible'; $ui.LogoDesenho.Visibility = 'Collapsed' } } catch {}

$conv = New-Object Windows.Media.BrushConverter
function Pincel([string]$Hex) { $conv.ConvertFromString($Hex) }

# ---------------------------------------------------------------------------- etapas (sequência)
$nomesEtapas = @('工具链', '代码', 'NVIDIA 与 AMD', '编译', '着色器', '选项与快捷方式')
$pesos = @(15, 10, 10, 40, 20, 5)
$etapaUi = @()
for ($i = 0; $i -lt 6; $i++) {
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,3,12,3'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '26'
    $c2 = New-Object Windows.Controls.ColumnDefinition; $c2.Width = '*'
    $c3 = New-Object Windows.Controls.ColumnDefinition; $c3.Width = 'Auto'
    $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2); $g.ColumnDefinitions.Add($c3)
    $num = New-Object Windows.Controls.Border
    $num.Width = 20; $num.Height = 20; $num.CornerRadius = 10; $num.HorizontalAlignment = 'Left'
    $num.BorderThickness = 1; $num.BorderBrush = Pincel '#3A475A'
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = [string]($i + 1); $t.FontSize = 11; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    $t.Foreground = Pincel '#93A1B5'
    $num.Child = $t
    $nome = New-Object Windows.Controls.TextBlock
    $nome.Text = $nomesEtapas[$i]; $nome.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($nome, 1)
    $st = New-Object Windows.Controls.TextBlock
    $st.FontSize = 11; $st.VerticalAlignment = 'Center'; $st.Foreground = Pincel '#93A1B5'
    [Windows.Controls.Grid]::SetColumn($st, 2)
    $g.Children.Add($num) | Out-Null; $g.Children.Add($nome) | Out-Null; $g.Children.Add($st) | Out-Null
    $ui.Etapas.Children.Add($g) | Out-Null
    $etapaUi += , @($num, $t, $st, $nome)
}
$estilos = @{
    ''      = @('#3A475A', 'Transparent', '#93A1B5', '')
    'run'   = @('#3ECD8F', '#10382A', '#3ECD8F', '进行中')
    'ok'    = @('#57C891', '#57C891', '#10301F', '已完成')
    'skip'  = @('#3A475A', 'Transparent', '#6E7D92', '已跳过')
    'fail'  = @('#EF6B61', '#EF6B61', '#3A0F0B', '失败')
    'off'   = @('#2A3442', 'Transparent', '#4F5D70', '')
}
function Mostrar-Etapa([int]$i, [string]$estado) {
    $e = $estilos[$estado]
    $etapaUi[$i][0].BorderBrush = Pincel $e[0]
    $etapaUi[$i][0].Background = Pincel $e[1]
    $etapaUi[$i][1].Foreground = Pincel $e[2]
    $etapaUi[$i][1].Text = if ($estado -eq 'ok') { [string][char]0x2713 } elseif ($estado -eq 'fail') { '!' } else { [string]($i + 1) }
    $etapaUi[$i][2].Text = $e[3]
    $etapaUi[$i][2].Foreground = Pincel $(if ($estado -eq 'fail') { '#EF6B61' } elseif ($estado -eq 'run') { '#3ECD8F' } else { '#93A1B5' })
    $etapaUi[$i][3].Opacity = $(if ($estado -eq 'off') { 0.4 } else { 1 })
}

# ---------------------------------------------------------------------------- preencher com o PC
$pc = Detectar-PC
$ui.PcGpu.Text = $pc.Gpu
if ($pc.Serie -ge 20) {
    $ui.PcSerieTxt.Text = if ($pc.VramGB -gt 0) { "RTX $($pc.Serie) · $($pc.VramGB) GB" } else { "RTX $($pc.Serie)" }
} else { $ui.PcSerie.Visibility = 'Collapsed' }
$ui.PcCpu.Text = $pc.Cpu
$ui.PcRam.Text = "$($pc.RamGB) GB" + $(if ($pc.RamGB -lt 32) { '  （项目建议 32 GB）' } else { '' })
if ($pc.RamGB -lt 32) { $ui.PcRam.Foreground = Pincel '#E7B24C' }
$ui.PcWin.Text = $pc.Windows
$ui.PcWin.ToolTip = $pc.Windows
if ($pc.Build -lt 22000) {
    $ui.PcWin.Foreground = Pincel '#E7B24C'
    $ui.PcWin.ToolTip = 'Windows 10：安装器会下载微软 Direct3D 12 运行库（见 DirectX 一行）。'
}
# DirectX: no Windows 11 o do sistema serve; no Windows 10 vale o Agility SDK ao lado do victory.exe
function Mostrar-DX($agility, [bool]$compilado) {
    if ($pc.Build -ge 22000) {
        $ui.PcDx.Text = '12 · 着色器模型 6.6+'; $ui.PcDx.Foreground = Pincel '#57C891'
        $ui.PcDx.ToolTip = 'Windows 11 自带的 Direct3D 12 已包含游戏内核所需的着色器模型 6.6。'
    } elseif ($agility) {
        $ui.PcDx.Text = "12 · Agility SDK $agility"; $ui.PcDx.Foreground = Pincel '#57C891'
        $ui.PcDx.ToolTip = '已使用 darner.exe 目录中的微软 Direct3D 12（target\release\D3D12）：着色器模型 6.6 已启用。'
    } elseif ($compilado) {
        $ui.PcDx.Text = '12 · SM 6.5 · 缺少 Agility SDK'; $ui.PcDx.Foreground = Pincel '#E5484D'
        $ui.PcDx.ToolTip = 'darner.exe 已编译，但旁边缺少微软 Direct3D 12：Windows 10 下游戏无法启动。点“更新并编译”即可下载。'
    } else {
        $ui.PcDx.Text = '12 · SM 6.5 · 将自动更新'; $ui.PcDx.Foreground = Pincel '#E7B24C'
        $ui.PcDx.ToolTip = 'Windows 10 的 DirectX 12 只支持到着色器模型 6.5，而游戏内核需要 6.6。安装时会下载微软 Direct3D 12（Agility SDK，约 22 MB），放在 darner.exe 旁边，不改动系统。'
    }
}
Mostrar-DX $null $false
if ($pc.Winget) {
    $ui.PcWgTxt.Text = 'winget ✓'
    $ui.PcWg.ToolTip = 'Git、Rust 和 C++ 编译器通过 winget 安装。'
} else {
    $ui.PcWgTxt.Text = '无 winget'; $ui.PcWg.Background = Pincel '#2F3B4D'; $ui.PcWgTxt.Foreground = Pincel '#93A1B5'
    $ui.PcWg.ToolTip = 'Windows 10 常见情况。缺失的组件（Git、Rust、C++ 编译器）会从各自官网下载，并校验数字签名。'
}
$ui.PcGpu.ToolTip = $pc.Gpu; $ui.PcCpu.ToolTip = $pc.Cpu

# ---------------------------------------------------------------------------- opções do jogo (as do F1)
# Cada linha: chave do victory-settings.txt, rótulo, pares valor/texto, valor padrão do launcher.
# Valor '' = não definido (o padrão do próprio VIctory). O F1 grava e lê o mesmo arquivo.
$definicoes = @(
    @{ G = '画面' }
    @{ K = 'VICTORY_MENU_CONSOLE'; L = '主机模式'; V = @('series-s', 'Series S', 'series-x', 'Series X'); D = 'series-x'
       T = 'Series S：内部 720p，显存占用低得多。Series X：1440p，需要 8 GB 以上显存。' }
    @{ K = 'VICTORY_MENU_RES'; L = '分辨率'; V = @('1440', '1440p', '1080to1440', '1080p→1440p', '4k', '4K'); D = '1440'
       T = '仅 Series X 可用。Series S 下分辨率跟随 DLSS 模式（质量 720、均衡 626、性能 540）。' }
    @{ K = 'VICTORY_MENU_DLSS'; L = 'DLSS'; V = @('quality', '质量', 'balanced', '均衡', 'performance', '性能', 'dlaa', 'DLAA', 'off', '关'); D = 'quality'
       T = 'DLAA 在 Series S 上不可用（游戏会在启动时卡住）。' }
    @{ K = 'VICTORY_DLSS_PRESET'; L = 'DLSS 模型'; V = @('', '默认', 'k', 'K', 'j', 'J', 'm', 'M', 'l', 'L'); D = '' }
    @{ G = '帧生成' }
    @{ K = 'VICTORY_MENU_FG_TYPE'; L = '类型'; V = @('auto', '自动', 'dlss', 'DLSS', 'fsr', 'FSR 3'); D = 'auto'
       T = 'DLSS：RTX 40/50。FSR 3（AMD）：任意显卡，最高 2 倍。自动 = 自行选择。' }
    @{ K = 'VICTORY_MENU_FRAMEGEN'; L = '倍率'; V = @('0', '关', '2', '2x', '3', '3x', '4', '4x', '6', '6x'); D = '0'
       T = '每个渲染帧输出的帧数。超过 2 倍仅在 RTX 50 的 DLSS 下可用。' }
    @{ K = 'VICTORY_MENU_FPS'; L = '帧率上限'; V = @('1000', '不限', '120', '120', '60', '60', '30', '30'); D = '1000' }
    @{ G = '光照（无光追）' }
    @{ K = 'VICTORY_AMBIENT'; L = '估算光照'; V = @('0.5', '0.5', '0.8', '0.8', '1', '1', '', '关'); D = '0.8'
       T = '估算光照在光追照亮区域的强度，1 更亮。' }
    @{ K = 'VICTORY_AMBIENT_AIR'; L = '雾上限'; V = @('1', '1', '1.5', '1.5', '2', '2', '', '不限'); D = '1.5'
       T = '限制室内雾气的浓度。' }
    @{ C = @(
        @{ K = 'VICTORY_AMBIENT_SPECULAR'; L = '估算反射'; On = '1'; Off = ''; D = '1' }
        @{ K = 'VICTORY_WATER_LIGHT'; L = '水面反光'; On = ''; Off = '0'; D = '' }
        @{ K = 'VICTORY_BVH_BUILDER'; L = '光线追踪（较慢）'; On = '1'; Off = ''; D = ''; T = '较慢且有瑕疵：RTX 5080 上从 35 帧降到 23.5 帧。' }
    ) }
    @{ G = '显示' }
    @{ C = @(
        @{ K = 'VICTORY_FULLSCREEN'; L = '全屏'; On = '1'; Off = ''; D = '' }
        @{ K = 'VICTORY_FPS_LINE'; L = '顶部显示 FPS'; On = '1'; Off = '0'; D = '1' }
        @{ K = 'VICTORY_PANEL'; L = 'F3 面板'; On = '1'; Off = '0'; D = '0' }
        @{ K = 'VICTORY_MOUSE_CAPTURE'; L = '锁定鼠标'; On = '1'; Off = ''; D = '' }
        @{ K = 'VICTORY_IME_ENGLISH'; L = '英文键盘'; On = '1'; Off = ''; D = '' }
    ) }
    @{ G = '显存' }
    @{ C = @(
        @{ K = 'VICTORY_POOL_SMALL'; L = '紧凑纹理'; On = '1'; Off = '0'; D = '0'
           T = '64 KB 以内的纹理只占所需空间（内核自 11/29 起的默认值）。3060 Ti 8 GB 上约省 1 GB 显存。若游戏因显卡报错退出，请取消勾选。' }
        @{ K = 'VICTORY_SLOT_EVICT_PERCENT'; L = '提前释放显存'; On = '75'; Off = ''; D = ''
           X = @{ VICTORY_SLOT_EVICT_LOW_PERCENT = '60'; VICTORY_SLOT_EVICT_MB = '512' }
           T = '显存占用到 75% 就开始清理闲置纹理（默认 85%），最多清到 60%，每次 512 MB。' }
        @{ K = 'VICTORY_LEVELS_ON_DEMAND'; L = '按需加载纹理层级'; On = 'auto'; Off = '0'; D = 'auto'
           T = '只为游戏实际用到的纹理层级分配显存（8 GB 及以下显卡自动开启）。3060 Ti 8 GB 上会把整个纹理上传（传输量 6 倍且显存吃满）：取消勾选则只上传可见层级。' }
        @{ K = 'VICTORY_LIBRARY_KEEP_MB'; L = '保留全部管线'; On = '0'; Off = ''; D = '0'
           T = '管线库超过 1 GB 时，只保留上次会话用到的，其余边玩边重建（会卡顿）。勾选则全部保留（约 1.2 GB）。' }
        @{ K = 'VICTORY_POOL_STATS'; L = '日志输出统计'; On = '1'; Off = ''; D = ''
           T = '诊断用：在日志里记录纹理块的显存占用，会占用少量 CPU。' }
    ) }
)
$segP = $win.FindResource('SegP'); $caixaSt = $win.FindResource('Caixa'); $rotuloSt = $win.FindResource('Rotulo')
$controles = [ordered]@{}   # chave -> @{ Tipo; Botoes (valor->radio) | Caixa, On, Off }
$originais = @{}            # valores do arquivo que nenhum botão representa (mantidos como estão)
$grupo = 0
foreach ($d in $definicoes) {
    if ($d.G) {
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = $d.G; $t.FontWeight = 'SemiBold'; $t.Margin = $(if ($grupo -eq 0) { '0,0,0,3' } else { '0,8,0,3' })
        $ui.Opcoes.Children.Add($t) | Out-Null; $grupo++
    } elseif ($d.K) {
        $g = New-Object Windows.Controls.Grid; $g.Height = 29
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '84'; $g.ColumnDefinitions.Add($c1)
        $g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))
        $l = New-Object Windows.Controls.TextBlock; $l.Text = $d.L; $l.Style = $rotuloSt
        $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'; $sp.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        $botoes = [ordered]@{}
        for ($i = 0; $i -lt $d.V.Count; $i += 2) {
            $rb = New-Object Windows.Controls.RadioButton
            $rb.GroupName = $d.K; $rb.Content = $d.V[$i + 1]; $rb.Style = $segP
            if ($d.T) { $rb.ToolTip = $d.T }
            $sp.Children.Add($rb) | Out-Null
            $botoes[$d.V[$i]] = $rb
        }
        if ($d.T) { $l.ToolTip = $d.T }
        $g.Children.Add($l) | Out-Null; $g.Children.Add($sp) | Out-Null
        $ui.Opcoes.Children.Add($g) | Out-Null
        $controles[$d.K] = @{ Tipo = 'seg'; Botoes = $botoes; D = $d.D; Linha = $g }
    } elseif ($d.C) {
        $w = New-Object Windows.Controls.WrapPanel; $w.Margin = '84,4,0,0'
        foreach ($c in $d.C) {
            $cb = New-Object Windows.Controls.CheckBox
            $cb.Content = $c.L; $cb.Style = $caixaSt; $cb.Margin = '0,2,16,2'
            if ($c.T) { $cb.ToolTip = $c.T }
            $w.Children.Add($cb) | Out-Null
            $controles[$c.K] = @{ Tipo = 'caixa'; Caixa = $cb; On = $c.On; Off = $c.Off; D = $c.D; X = $c.X }
        }
        $ui.Opcoes.Children.Add($w) | Out-Null
    }
}
function Definir-Opcao([string]$k, [string]$v) {
    $c = $controles[$k]
    if ($c.Tipo -eq 'seg') {
        if ($c.Botoes.Contains($v)) { $c.Botoes[$v].IsChecked = $true; $originais.Remove($k) }
        else { foreach ($b in $c.Botoes.Values) { $b.IsChecked = $false }; $originais[$k] = $v }
    } else { $c.Caixa.IsChecked = ($v -eq $c.On) }
}
function Valor-Opcao([string]$k) {
    $c = $controles[$k]
    if ($c.Tipo -eq 'seg') {
        foreach ($v in $c.Botoes.Keys) { if ($c.Botoes[$v].IsChecked) { return $v } }
        if ($originais.ContainsKey($k)) { return $originais[$k] }
        return $c.D
    }
    if ($c.Caixa.IsChecked) { return $c.On } else { return $c.Off }
}
# O que a placa e o console permitem
$script:regrasAtivas = $true
function Regras {
    if (-not $script:regrasAtivas) { return }
    $script:regrasAtivas = $false
    try {
        $con = Valor-Opcao 'VICTORY_MENU_CONSOLE'
        $dl = $controles['VICTORY_MENU_DLSS'].Botoes
        $dl['dlaa'].IsEnabled = ($con -ne 'series-s') -and $pc.Serie -ge 20
        if ($con -eq 'series-s' -and $dl['dlaa'].IsChecked) { $dl['quality'].IsChecked = $true }
        foreach ($m in 'quality', 'balanced', 'performance') { $dl[$m].IsEnabled = $pc.Serie -ge 20 }
        $controles['VICTORY_MENU_RES'].Linha.IsEnabled = ($con -ne 'series-s')
        $tipo = $controles['VICTORY_MENU_FG_TYPE'].Botoes
        $tipo['dlss'].IsEnabled = $pc.Serie -ge 40
        if ($pc.Serie -lt 40 -and $tipo['dlss'].IsChecked) { $tipo['fsr'].IsChecked = $true }
        $tv = Valor-Opcao 'VICTORY_MENU_FG_TYPE'
        $usaDlssFg = $tv -eq 'dlss' -or ($tv -eq 'auto' -and $pc.Serie -ge 40)
        $q = $controles['VICTORY_MENU_FRAMEGEN'].Botoes
        $varios = $usaDlssFg -and $pc.Serie -ge 50
        foreach ($n in '3', '4', '6') {
            $q[$n].IsEnabled = $varios
            if (-not $varios -and $q[$n].IsChecked) { $q['2'].IsChecked = $true }
        }
        $controles['VICTORY_DLSS_PRESET'].Linha.IsEnabled = (Valor-Opcao 'VICTORY_MENU_DLSS') -ne 'off'
        # resumo na aba Instalação
        $quadros = Valor-Opcao 'VICTORY_MENU_FRAMEGEN'
        $fgTxt = if ($quadros -eq '0') { '不开帧生成' } else { '{0} {1}x' -f $(if ($usaDlssFg) { 'DLSS FG' } else { 'FSR 3' }), $quadros }
        $ui.ResumoPerfil.Text = '配置：{0}、DLSS {1}、{2}。可在“游戏选项”里修改。' -f $(if ($con -eq 'series-s') { 'Series S' } else { 'Series X' }), (Valor-Opcao 'VICTORY_MENU_DLSS'), $fgTxt
    } finally { $script:regrasAtivas = $true }
}
# Perfil sugerido para a placa: RTX 20/30 (e outras) -> Series S + FSR 3 2x + luz 1;
# RTX 40/50 -> DLSS FG 2x, Series X se a placa tiver mais de 8 GB.
function Aplicar-Sugestao {
    $script:regrasAtivas = $false
    foreach ($k in $controles.Keys) { Definir-Opcao $k $controles[$k].D }
    $grande = $pc.Serie -ge 40 -and ($pc.VramGB -eq 0 -or $pc.VramGB -gt 8)
    Definir-Opcao 'VICTORY_MENU_CONSOLE' $(if ($grande) { 'series-x' } else { 'series-s' })
    Definir-Opcao 'VICTORY_MENU_FRAMEGEN' '2'
    Definir-Opcao 'VICTORY_MENU_FG_TYPE' $(if ($pc.Serie -ge 40) { 'dlss' } else { 'fsr' })
    if ($pc.Serie -lt 40) { Definir-Opcao 'VICTORY_AMBIENT' '1' }
    if ($pc.Serie -lt 20) { Definir-Opcao 'VICTORY_MENU_DLSS' 'off' }
    # placas de até 8 GB: texturas pequenas compactas e liberar texturas mais cedo
    if ($pc.VramGB -gt 0 -and $pc.VramGB -le 8) {
        Definir-Opcao 'VICTORY_POOL_SMALL' '1'
        Definir-Opcao 'VICTORY_SLOT_EVICT_PERCENT' '75'
        Definir-Opcao 'VICTORY_LEVELS_ON_DEMAND' '0'
    }
    $script:regrasAtivas = $true
    Regras
}
foreach ($c in $controles.Values) {
    if ($c.Tipo -eq 'seg') { foreach ($b in $c.Botoes.Values) { $b.Add_Checked({ Regras; $ui.OpcNota.Text = '已修改：保存后生效。' }) } }
    else { $c.Caixa.Add_Click({ $ui.OpcNota.Text = '已修改：保存后生效。' }) }
}
# victory-settings.txt: mantém as linhas que esta tela não mostra (as avançadas do F1)
function Ler-Arquivo([string]$arq) {
    $m = [ordered]@{}
    if (Test-Path -LiteralPath $arq) {
        foreach ($l in Get-Content -LiteralPath $arq) { if ($l -match '^\s*(?:VICTORY|DARNER)_([A-Z0-9_]+)\s*=(.*)$') { $m['VICTORY_' + $Matches[1]] = $Matches[2].Trim() } }
    }
    $m
}
function Texto-Opcoes([string]$arq) {
    $m = Ler-Arquivo $arq
    foreach ($k in $controles.Keys) {
        $v = Valor-Opcao $k
        $m[$k] = $v
        # caixas que gravam mais de uma chave (ex.: as três do SLOT_EVICT)
        $x = $controles[$k].X
        if ($x) { foreach ($xk in $x.Keys) { $m[$xk] = $(if ($v -eq $controles[$k].On) { $x[$xk] } else { '' }) } }
    }
    $t = "# Saved by the F1 menu; applied over the play settings at every start (an empty value: unset).`r`n"
    $t += "# 同时由 Victory-CN 启动器编辑 (github.com/ajufeng/Victory-CN).`r`n"
    foreach ($k in $m.Keys) { $t += "$k=$($m[$k])`r`n" }
    $t
}
$script:pastaOpcoes = ''
function Carregar-Opcoes([string]$dest) {
    $arq = Arq-Opcoes $dest
    $script:pastaOpcoes = $dest
    Aplicar-Sugestao
    if (Test-Path -LiteralPath $arq) {
        $m = Ler-Arquivo $arq
        $script:regrasAtivas = $false
        foreach ($k in $controles.Keys) { if ($m.Contains($k)) { Definir-Opcao $k $m[$k] } }
        $script:regrasAtivas = $true
        Regras
        $ui.OpcNota.Text = '已从安装目录读取（与 F1 菜单同一份）。'
        Ver-FaixaMem $m $dest
    } else {
        $ui.OpcNota.Text = '已按你的显卡推荐。'
        $ui.FaixaMem.Visibility = 'Collapsed'
    }
}
# Placas de até 8 GB, já instaladas: os ajustes de memória medidos na 3060 Ti 8 GB (30/11) numa faixa
# com "应用". Nada é gravado sem o clique; "以后再说" fica lembrado na pasta.
$memRecomendado = [ordered]@{
    VICTORY_LEVELS_ON_DEMAND = '0'; VICTORY_POOL_SMALL = '1'; VICTORY_SLOT_EVICT_PERCENT = '75'; VICTORY_LIBRARY_KEEP_MB = '0'
}
function Ver-FaixaMem($m, [string]$dest) {
    $falta = @($memRecomendado.Keys | Where-Object { [string]$m[$_] -ne $memRecomendado[$_] })
    $dispensou = Test-Path -LiteralPath (Join-Path $dest '.instalador-memoria-dispensada')
    $oito = $pc.VramGB -gt 0 -and $pc.VramGB -le 8
    $ui.FaixaMem.Visibility = $(if ($oito -and $falta.Count -and -not $dispensou) { 'Visible' } else { 'Collapsed' })
    $ui.FaixaMem.ToolTip = '开启：紧凑纹理、提前释放显存、保留全部管线。关闭：按需加载纹理层级（3060 Ti 8 GB 上显存会从约 6.2 GB 涨到 7.4 GB）。写入 darner-settings.txt。'
}
# O script de jogo do VIctory: scripts\play-nvidia.ps1 (desde a v2026.11.30.03) ou play-foxhound.ps1 (antes).
function Tem-ScriptJogo($dest) {
    (Test-Path (Join-Path $dest 'scripts\play-nvidia.ps1')) -or (Test-Path (Join-Path $dest 'scripts\play-foxhound.ps1'))
}
# jogar.ps1/jogar.cmd: escolhem o script na hora de jogar, então servem às duas versões.
function Escrever-Jogar($dest, $exe) {
    $l = @(
        '# 由 Victory-CN 启动器创建 (github.com/ajufeng/Victory-CN).',
        '# 游戏选项保存在 darner-settings.txt（游戏内 F1 菜单或安装器“游戏选项”页）。',
        "`$ErrorActionPreference = 'Continue'",
        'Set-Location $PSScriptRoot',
        "`$s = Join-Path `$PSScriptRoot 'scripts\play-nvidia.ps1'",
        "if (-not (Test-Path `$s)) { `$s = Join-Path `$PSScriptRoot 'scripts\play-foxhound.ps1' }",
        ("& `$s -Exe '{0}'" -f ($exe -replace "'", "''"))
    )
    Set-Content -Path (Join-Path $dest 'jogar.ps1') -Value $l -Encoding UTF8
    Set-Content -Path (Join-Path $dest 'jogar.cmd') -Encoding ASCII -Value @(
        '@echo off', 'powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0jogar.ps1"', 'if errorlevel 1 pause')
}
# Um jogar.ps1 antigo chama scripts\play-foxhound.ps1 fixo: depois de atualizar o VIctory ele não abre o jogo.
function Reparar-Jogar($dest) {
    $jp = Join-Path $dest 'jogar.ps1'
    if (-not (Test-Path $jp)) { return $false }
    $t = Get-Content -LiteralPath $jp -Raw
    if ($t -notmatch "PSScriptRoot 'scripts\\play-foxhound\.ps1'\) -Exe") { return $false }
    if (-not (Test-Path (Join-Path $dest 'scripts\play-nvidia.ps1'))) { return $false }
    $m = [regex]::Match($t, "-Exe\s*=?\s*'((?:[^']|'')+)'")
    if (-not $m.Success) { return $false }
    try { Escrever-Jogar $dest ($m.Groups[1].Value -replace "''", "'"); return $true } catch { return $false }
}
# 1.1.4 会把「darner play」的默认项写进 darner-settings.txt；现在 Darner 自己把默认值交给
# play-nvidia.ps1（darner play-defaults），写进去的行反而把值钉住（SUBMIT_SPLIT 和 PRESENT_QUEUE
# 又被改回关闭）。这里删掉 1.1.4 加的那一段，返回删了多少行。
# 标记兼容两种：本中文版 v1.0.1–v1.0.2 写的英文行，以及上游葡语版写的行。
function Limpar-Padroes([string]$d) {
    if (-not (Eh-Darner $d)) { return 0 }
    $arq = Arq-Opcoes $d -Gravar
    if (-not (Test-Path -LiteralPath $arq)) { return 0 }
    $linhas = [IO.File]::ReadAllLines($arq)
    $fica = New-Object System.Collections.Generic.List[string]
    $dentro = $false; $n = 0
    foreach ($l in $linhas) {
        if ($l -match '^\s*#\s*(Padrões do "darner play"|darner play defaults written by the installer)') { $dentro = $true; $n++; continue }
        if ($dentro -and $l -match '^\s*DARNER_[A-Z0-9_]+\s*=') { $n++; continue }
        $dentro = $false; $fica.Add($l)
    }
    if ($n -gt 0) { [IO.File]::WriteAllText($arq, (($fica -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding($false))) }
    $n
}
function Salvar-Opcoes {
    $dest = Pasta-Proj $ui.TxtPasta.Text.Trim().Trim('"')
    if (-not (Tem-ScriptJogo $dest)) {
        $ui.OpcNota.Text = '尚未安装：安装时写入。'; return $false
    }
    $arq = Arq-Opcoes $dest -Gravar
    try {
        [IO.File]::WriteAllText($arq, (Texto-Para $dest (Texto-Opcoes (Arq-Opcoes $dest))))
        $ui.OpcNota.Text = '已保存，下次游戏生效。'
        return $true
    } catch { $ui.OpcNota.Text = "保存失败：$($_.Exception.Message)"; return $false }
}
function Mostrar-Aba([string]$qual) {
    foreach ($n in 'PainelInst', 'PainelJogo', 'PainelExp') { $ui[$n].Visibility = $(if ($n -eq $qual) { 'Visible' } else { 'Hidden' }) }
}
$ui.AbaInst.Add_Checked({ Mostrar-Aba 'PainelInst' })
$ui.AbaJogo.Add_Checked({ Mostrar-Aba 'PainelJogo' })
$ui.AbaExp.Add_Checked({ Mostrar-Aba 'PainelExp'; if (-not $X.Done -and -not $timerExp.IsEnabled) { Carregar-Exp } })
$ui.ResumoPerfil.Add_MouseLeftButtonUp({ $ui.AbaJogo.IsChecked = $true })
$ui.BtnPadrao.Add_Click({ Aplicar-Sugestao; $ui.OpcNota.Text = '已恢复推荐值：保存后生效。' })
$ui.BtnSalvar.Add_Click({ [void](Salvar-Opcoes) })
$ui.BtnMemAplicar.Add_Click({
    foreach ($k in $memRecomendado.Keys) { Definir-Opcao $k $memRecomendado[$k] }
    if (Salvar-Opcoes) { $ui.FaixaMem.Visibility = 'Collapsed'; $ui.OpcNota.Text = '内存调整已保存，下次游戏生效。' }
})
$ui.BtnMemDepois.Add_Click({
    $ui.FaixaMem.Visibility = 'Collapsed'
    $dest = Pasta-Proj $ui.TxtPasta.Text.Trim().Trim('"')
    try { [IO.File]::WriteAllText((Join-Path $dest '.instalador-memoria-dispensada'), (Get-Date -Format s)) } catch {}
})
Aplicar-Sugestao
$ui.Preload.IsChecked = $true
# lembra o último caminho usado: antes só vinha de -Pasta/-Jogo ou do padrão fixo, então cada abertura voltava ao D:\GTA6\Darner
$script:estadoArq = Join-Path $env:LOCALAPPDATA 'Victory-CN\launcher.json'
$script:estado = $null
if (Test-Path -LiteralPath $script:estadoArq) {
    try { $script:estado = ([IO.File]::ReadAllText($script:estadoArq)).TrimStart([char]0xFEFF) | ConvertFrom-Json } catch { $script:estado = $null }
}
function Salvar-Estado {
    try {
        $dir = Split-Path -Parent $script:estadoArq
        New-Item -ItemType Directory -Force $dir | Out-Null
        $j = @{ pasta = $ui.TxtPasta.Text.Trim().Trim('"'); jogo = $ui.TxtJogo.Text.Trim().Trim('"') } | ConvertTo-Json
        [IO.File]::WriteAllText($script:estadoArq, $j, (New-Object Text.UTF8Encoding($false)))
    } catch {}
}
# pasta padrão: a última usada; senão C:\Victory (instalação antiga) ou D:\GTA6\Darner
if (-not $Pasta) {
    if ($script:estado -and $script:estado.pasta) { $Pasta = [string]$script:estado.pasta }
    else { $Pasta = if (Test-Path -LiteralPath 'C:\Victory\VIctory-NVIDIA') { 'C:\Victory' } else { 'D:\GTA6\Darner' } }
}
if (-not $Jogo -and $script:estado -and $script:estado.jogo) { $Jogo = [string]$script:estado.jogo }
$ui.TxtPasta.Text = $Pasta
$ui.TxtJogo.Text = $Jogo
$ui.Status.Text = '确认推荐配置后点“安装”。'

# ---------------------------------------------------------------------------- instalação e cache da pasta (em segundo plano)
function Fmt-Bytes([double]$b) {
    if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } elseif ($b -gt 0) { '{0:N0} KB' -f ($b / 1KB) } else { '0' }
}
# Três partes em paralelo, cada uma mostrada assim que fica pronta:
#   rápida (local): git, victory.exe, arquivos NVIDIA/AMD, atalho  -> botões, selo, versão, opções
#   online: commits novos no VIctory-NVIDIA e última release      -> aviso de versão nova
#   cache (local, lenta): tamanhos das pastas e "warm --limit 0"   -> cartões de shaders/pipelines
$varredura = {
    param($R, [int]$geracao, [string]$dest)
    . ([scriptblock]::Create($R.Comum))
    $res = @{}
    $res.Darner = Eh-Darner $dest
    function Tam([string]$dir) {
        $n = 0; $b = 0
        if (Test-Path $dir) {
            try { foreach ($f in [IO.Directory]::EnumerateFiles($dir, '*', 'AllDirectories')) { $n++; $b += ([IO.FileInfo]$f).Length } } catch {}
        }
        , @($n, $b)
    }
    # a instalação desta pasta (rápido)
    $res.Git = Test-Path (Join-Path $dest '.git')
    $exe = Caminho-Exe $dest
    $res.Exe = Test-Path $exe
    # victory.exe pronto (baixado): build-oficial.json diz de qual commit oficial ele é
    $mp = Join-Path $dest 'build-oficial.json'
    if (Test-Path $mp) { try { $res.Pronto = Get-Content $mp -Raw | ConvertFrom-Json } catch {} }
    if ($res.Pronto -and -not $res.Git) {
        # instalado pelo zip, sem git: o código conta como baixado, na versão da marca
        $res.Git = $true; $res.SemGit = $true
        $res.Commit = [string]$res.Pronto.nome
        try { $res.CommitData = ([datetime]$res.Pronto.commit_data).ToLocalTime().ToString('dd/MM HH:mm') } catch {}
    } elseif ($res.Git) {
        if (Get-Command git -ErrorAction SilentlyContinue) {
            $res.Commit = (git -C $dest log -1 --format='%h' 2>$null) -join ''
            $res.CommitData = (git -C $dest log -1 --format='%cd' --date=format:'%d/%m %H:%M' 2>$null) -join ''
        } else { $res.Commit = '已安装' }
    }
    if ($res.Exe) { $i = Get-Item $exe; $res.ExeData = $i.LastWriteTime; $res.ExeB = $i.Length }
    if ($res.Git -and -not $res.SemGit -and -not $res.Pronto) {
        # código mais novo que o victory.exe (puxado, mas não compilado)?
        $ref = Join-Path $dest '.git\refs\heads\main'
        if (-not (Test-Path $ref)) { $ref = Join-Path $dest '.git\HEAD' }
        if ($res.Exe -and (Test-Path $ref)) { $res.Recompilar = (Get-Item $ref).LastWriteTime -gt $res.ExeData.AddMinutes(1) }
    }
    $res.Nvidia = Test-Path (Join-Path $dest 'nvidia-sdk\Streamline\bin\x64\sl.interposer.dll')
    $res.Amd = Test-Path (Join-Path $dest 'amd-sdk\FidelityFX\bin\amd_fidelityfx_framegeneration_dx12.dll')
    $agil = Join-Path $dest 'target\release\D3D12\D3D12Core.dll'
    if (Test-Path $agil) {
        $fv = (Get-Item $agil).VersionInfo.FileVersion
        $res.Agility = if ($fv -match '^(\d+)\.(\d+)') { "$($Matches[1]).$($Matches[2])" } else { '已安装' }
    }
    $jp = Join-Path $dest 'jogar.ps1'
    if (Test-Path $jp) {
        $m = Select-String -Path $jp -Pattern "-Exe\s*=?\s*'((?:[^']|'')+)'" | Select-Object -First 1
        if ($m) { $res.JogoExe = $m.Matches[0].Groups[1].Value -replace "''", "'" }
    }
    if ($R.Gen -ne $geracao) { return }
    $R.Rapido = $res.Clone(); $R.RapidoPronto = $true

    # cache compartilhado (todas as instalações): pode levar alguns segundos
    $base = Join-Path (Pasta-Dados) 'cache'
    # Nada mudou desde a última leitura (exe, pipelines, shaders, cache do driver)? Usa a de antes: contar
    # 200 mil arquivos e rodar o "warm --limit 0" a cada 5 minutos pesava na CPU, no disco e na memória.
    # Só o exe e os arquivos de pipelines (sem o .lock): o próprio "warm --limit 0" mexe na pasta de
    # shaders e no cache do driver, e com eles na conta ele rodava de novo a cada leitura.
    function Assinatura {
        $marcas = @("$dest")
        if (Test-Path -LiteralPath $exe) { $marcas += (Get-Item -LiteralPath $exe).LastWriteTimeUtc.Ticks }
        foreach ($a in @(Get-ChildItem (Join-Path $base 'pipelines') -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ne '.lock' } | Sort-Object Name)) {
            $marcas += "$($a.Name):$($a.Length):$($a.LastWriteTimeUtc.Ticks)"
        }
        $marcas -join '|'
    }
    $assin = Assinatura
    # a última leitura fica num arquivo da pasta: abrir o instalador de novo não refaz a conta
    $arqCache = Join-Path $dest '.instalador-cache.json'
    if (-not $R.CacheRes -and -not $R.CacheLido -and (Test-Path -LiteralPath $arqCache)) {
        $R.CacheLido = $true
        try {
            $j = Get-Content -LiteralPath $arqCache -Raw | ConvertFrom-Json
            $h = @{}; foreach ($pr in $j.Res.PSObject.Properties) { $h[$pr.Name] = $pr.Value }
            if ($h.PipesData) { try { $h.PipesData = [datetime]$h.PipesData } catch { $h.Remove('PipesData') } }
            $R.CacheRes = $h; $R.CacheAssin = [string]$j.Assin
        } catch {}
    }
    if ($R.CacheAssin -eq $assin -and $R.CacheRes) {
        foreach ($k in $R.CacheRes.Keys) { $res[$k] = $R.CacheRes[$k] }
        if ($R.Gen -eq $geracao) { $R.Res = $res; $R.Done = $true }
        return
    }
    $sh = Tam (Join-Path $base 'shaders'); $res.ShN = $sh[0]; $res.ShB = $sh[1]
    $res.DxB = (Tam (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'))[1]
    $wd = Join-Path $base 'pipelines\warm-done.txt'
    $res.PipesData = if (Test-Path $wd) { (Get-Item $wd).LastWriteTime } else { $null }
    # Pipelines prontos PARA ESTE victory.exe: "warm --limit 0" calcula a impressão digital
    # dele (tradutor + driver + caminho do programa + placa) e só conta, sem criar nada.
    $res.Pipes = $null
    # um warm de uma leitura anterior ainda rodando: não abre outro darner.exe junto
    if ($res.Exe -and $R.WarmRodando) {
        foreach ($k in 'Pipes', 'Conhecidos', '显卡', 'Ruins', 'Faltam') { if ($R.CacheRes -and $R.CacheRes.ContainsKey($k)) { $res[$k] = $R.CacheRes[$k] } }
    } elseif ($res.Exe) {
        $R.WarmRodando = $true
        try {
            $psi = New-Object Diagnostics.ProcessStartInfo
            # o próprio exe (sem cmd no meio), para a prioridade baixa valer nele
            $psi.FileName = $exe
            $psi.Arguments = 'warm --limit 0'
            $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
            $psi.WorkingDirectory = $dest
            $psi.EnvironmentVariables['VICTORY_LOG'] = 'error'; $psi.EnvironmentVariables['DARNER_LOG'] = 'error'
            $p = [Diagnostics.Process]::Start($psi)
            try { $p.PriorityClass = 'BelowNormal' } catch {}   # só conta: não disputa a CPU com o resto do PC
            $saida = $p.StandardOutput.ReadToEndAsync(); $erros = $p.StandardError.ReadToEndAsync()
            if (-not $p.WaitForExit(120000)) { try { $p.Kill() } catch {} }
            $R.WarmRodando = $false
            $txt = $saida.Result + "`n" + $erros.Result
            if ($txt -match '(\d+) pipelines known, (\d+) made before \(([0-9a-f]+), on ([^)]*)\), (\d+) bad; (\d+) to make') {
                $res.Conhecidos = [int]$Matches[1]; $res.Pipes = [int]$Matches[2]
                $res.Placa = $Matches[4]; $res.Ruins = [int]$Matches[5]; $res.Faltam = [int]$Matches[6]
            } elseif ($txt -match '(\d+) pipelines known, \d+ to warm, named in [\d.]+ s \(\d+ have no host pipeline here\); (\d+) made before by what is in them \(([0-9a-f]+), on ([^)]*)\), (\d+) the same as another, (\d+) bad; (\d+) to make') {
                # formato do VIctory v2026.11.30.02+ (marcas por nome; os gêmeos contam como prontos)
                $res.Conhecidos = [int]$Matches[1]; $res.Pipes = [int]$Matches[2] + [int]$Matches[5]
                $res.Placa = $Matches[4]; $res.Ruins = [int]$Matches[6]; $res.Faltam = [int]$Matches[7]
            }
        } catch {} finally { $R.WarmRodando = $false }
    }
    $guarda = @{}
    foreach ($k in 'ShN', 'ShB', 'DxB', 'PipesData', 'Pipes', 'Conhecidos', '显卡', 'Ruins', 'Faltam') { if ($res.ContainsKey($k)) { $guarda[$k] = $res[$k] } }
    $assin = Assinatura   # depois do warm: o que ele mesmo escreveu não conta como mudança
    $R.CacheRes = $guarda; $R.CacheAssin = $assin
    if (Test-Path -LiteralPath $dest) {
        try {
            $gj = $guarda.Clone(); if ($gj.PipesData) { $gj.PipesData = ([datetime]$gj.PipesData).ToString('o') }
            @{ Assin = $assin; Res = $gj } | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $arqCache -Encoding UTF8
        } catch {}
    }
    if ($R.Gen -eq $geracao) { $R.Res = $res; $R.Done = $true }
}
# versão nova? (compara o commit local com o main do Darner no GTA Hub), em paralelo
$varreduraOnline = {
    param($R, [int]$geracao, [string]$dest)
    . ([scriptblock]::Create($R.Comum))
    $o = @{ Atras = 0; Verificou = $false; Migrar = $false }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $cab = @{ 'User-Agent' = 'Victory-CN-Launcher'; 'Accept' = 'application/vnd.github+json' }
    # a versão pronta mais nova (pré-releases darner-oficial-<commit> do ajcorrea/Victory-NVIDIA)
    try {
        $rels = Invoke-RestMethod -Uri 'https://api.github.com/repos/ajcorrea/Victory-NVIDIA/releases?per_page=30' -Headers $cab -TimeoutSec 30
        $rl = @($rels) | Where-Object { -not $_.draft -and $_.tag_name -like 'darner-oficial-*' } | Sort-Object { [datetime]$_.created_at } -Descending | Select-Object -First 1
        if ($rl) {
            $arqs = @{}; foreach ($a in @($rl.assets)) { $arqs[$a.name] = $a.browser_download_url }
            $w = Invoke-WebRequest -Uri $arqs['build.json'] -Headers @{ 'User-Agent' = 'Victory-CN-Launcher' } -TimeoutSec 30 -UseBasicParsing
            $txt = if ($w.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($w.Content) } else { [string]$w.Content }
            $b = $txt.TrimStart([char]0xFEFF) | ConvertFrom-Json
            $en = if ($arqs['darner.exe']) { 'darner.exe' } else { 'victory.exe' }
            if ($b.commit -match '^[0-9a-f]{40}$' -and $b.exe_sha256 -and $arqs[$en] -and $arqs[$b.zip]) {
                $o.Pronto = @{ Nome = [string]$b.nome; Commit = [string]$b.commit; ExeHash = [string]$b.exe_sha256; ZipHash = [string]$b.zip_sha256
                               ExeUrl = $arqs[$en]; ZipUrl = $arqs[$b.zip]; Bytes = [int64]$b.exe_bytes
                               Data = ([datetime]$b.data).ToLocalTime(); Json = $txt.TrimStart([char]0xFEFF) }
            }
        }
    } catch {}
    $local = ''
    if ((Test-Path (Join-Path $dest '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) { $local = (git -C $dest rev-parse HEAD 2>$null) -join '' }
    elseif (Test-Path (Join-Path $dest 'build-oficial.json')) { try { $local = [string](Get-Content (Join-Path $dest 'build-oficial.json') -Raw | ConvertFrom-Json).commit } catch {} }
    if ($local) {
        $api = 'https://git.gtahub.st/api/v1/repos/TrustNo1/Darner'
        # 旧的代码来源（VIctory 的 GitHub、Darner 的 Codeberg，两个都已下线）：点更新时会迁移到 GTA Hub
        if (Test-Path (Join-Path $dest '.git')) {
            $origem = (git -C $dest remote get-url origin 2>$null) -join ''
            if ($origem -notmatch 'git\.gtahub\.st/TrustNo1/Darner') { $o.Migrar = $true }
        }
        $cabCb = @{ 'User-Agent' = 'Victory-CN-Launcher'; 'Accept' = 'application/json' }
        try {
            # os 50 commits mais novos do main: quantos vêm antes do commit desta pasta
            # (o PowerShell 5.1 devolve a lista JSON como um item só: o ForEach-Object abre)
            $cs = @((Invoke-RestMethod -Uri "$api/commits?sha=main&limit=50&stat=false&verification=false&files=false" -Headers $cabCb -TimeoutSec 15) | ForEach-Object { $_ })
            $pos = -1
            for ($k = 0; $k -lt $cs.Count; $k++) { if ([string]$cs[$k].sha -eq $local) { $pos = $k; break } }
            if ($pos -ge 0) { $o.Atras = $pos }
            elseif (-not (Eh-Darner $dest)) { $o.Migrar = $true; $o.Atras = -1 }
            else { $o.Atras = -1 }
            if ($o.Atras -ne 0 -and $cs.Count) {
                $o.NovoData = ([datetime]$cs[0].commit.committer.date).ToLocalTime()
                $o.NovoMsg = ([string]$cs[0].commit.message -split "`n")[0]
            }
            $o.Verificou = $true
        } catch {
            # sem API: pelo menos o commit mais novo
            if (Get-Command git -ErrorAction SilentlyContinue) {
                # 不弹任何登录框：清空凭据助手并关掉终端提示，顺带固定 HTTP/1.1（这台机器上 HTTP/2 握手会失败）
                $env:GIT_TERMINAL_PROMPT = '0'
                $remoto = ((git -c credential.helper= -c core.askpass= -c http.version=HTTP/1.1 ls-remote https://git.gtahub.st/TrustNo1/Darner.git refs/heads/main 2>$null) -join '') -split '\s' | Select-Object -First 1
                if ($remoto) { $o.Verificou = $true; if ($remoto -ne $local) { $o.Atras = -1; if (-not (Eh-Darner $dest)) { $o.Migrar = $true } } }
            }
        }
        try {
            $rel = @((Invoke-RestMethod -Uri "$api/releases?limit=1" -Headers $cabCb -TimeoutSec 10) | ForEach-Object { $_ })
            if ($rel.Count) { $o.Release = [string]$rel[0].tag_name }
        } catch {}
    }
    if ($R.Gen -eq $geracao) { $R.Online = $o; $R.OnlineDone = $true }
}
$R = [hashtable]::Synchronized(@{ Done = $false; RapidoPronto = $false; OnlineDone = $false; Gen = 0; Comum = $ComumTxt })
function Destino-Atual { Pasta-Proj $ui.TxtPasta.Text.Trim().Trim('"') }
# As tarefas em segundo plano das varreduras: as que terminaram são fechadas na próxima, senão
# cada atualização automática deixava um runspace aberto e a memória do instalador só crescia.
$script:jobs = New-Object Collections.ArrayList
function Iniciar-Job($bloco, [object[]]$args2) {
    foreach ($t in @($script:jobs)) {
        if ($t.H.IsCompleted) {
            try { [void]$t.P.EndInvoke($t.H) } catch {}
            try { $t.P.Dispose(); $t.Rs.Dispose() } catch {}
            $script:jobs.Remove($t)
        }
    }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $j = [powershell]::Create(); $j.Runspace = $rs
    [void]$j.AddScript($bloco.ToString())
    foreach ($a in $args2) { [void]$j.AddArgument($a) }
    $h = $j.BeginInvoke()
    [void]$script:jobs.Add(@{ P = $j; Rs = $rs; H = $h })
}
$script:aplicou = @{}
$script:modoTocado = $false
# 按钮文字跟着模式走：直接下载只是换 darner.exe，不该写“编译”
function Texto-Botao {
    if ($S.Running) { return $null }
    $res = $script:resLocal
    if (-not $res) { return $null }
    $o = $script:resOnline
    if ($res.Git -and $o -and $o.Migrar) { return '迁移' }
    $pr = [bool]$ui.ModoPronto.IsChecked
    if ($res.Git -and $res.Exe) { if ($pr) { '更新' } else { '更新并编译' } }
    elseif ($res.Git) { if ($pr) { '下载 darner.exe' } else { '编译并完成' } }
    else { '安装' }
}
function Mostrar-Modo {
    $pr = [bool]$ui.ModoPronto.IsChecked
    if (-not $S.Running) { foreach ($i in 0, 3) { Mostrar-Etapa $i $(if ($pr) { 'off' } else { '' }) } }
    $o = $script:resOnline
    if (-not $pr) {
        $ui.ProntoInfo.Text = '在本机编译：需要 Git、Rust 和 Visual Studio C++（C 盘约 8 GB）。'
        $ui.ProntoInfo.Foreground = Pincel '#93A1B5'
    } elseif (-not $script:aplicou.Online -and -not ($script:silencioso -and $o)) {
        $ui.ProntoInfo.Text = '正在查找可下载的 darner.exe' + @('.', '..', '...')[$script:giro % 3]
        $ui.ProntoInfo.Foreground = Pincel '#93A1B5'
    } elseif ($o -and $o.Pronto) {
        $ui.ProntoInfo.Text = '官方 {0} · {1} · {2} · 无需 Git、Rust 或 Visual Studio' -f $o.Pronto.Nome, $o.Pronto.Data.ToString('dd/MM HH:mm'), (Fmt-Bytes $o.Pronto.Bytes)
        $ui.ProntoInfo.Foreground = Pincel '#93A1B5'
    } else {
        $ui.ProntoInfo.Text = '未找到可下载的 darner.exe（网络问题？）：请选择“在本机编译”。'
        $ui.ProntoInfo.Foreground = Pincel '#E7B24C'
    }
    $rot = Texto-Botao
    if ($rot) { $ui.BtnInstalar.Content = $rot }
}
$ui.ModoCompilar.Add_Checked({ $script:modoTocado = $true; $ui.Erro.Visibility = 'Collapsed'; Mostrar-Modo; Mostrar-Aviso })
$ui.ModoPronto.Add_Checked({ $script:modoTocado = $true; $ui.Erro.Visibility = 'Collapsed'; Mostrar-Modo; Mostrar-Aviso })
Mostrar-Modo
# -Silencioso: atualização automática, sem apagar o que está na tela enquanto lê de novo;
# -SemOnline: só o que é local (a parte online fica como estava)
$script:silencioso = $false
function Varrer-Pasta([switch]$Silencioso, [switch]$SemOnline) {
    if ($S.Running) { return }
    try { Atualizar-DicaLogs } catch {}
    $p = $ui.TxtPasta.Text.Trim().Trim('"')
    if (-not $p -or -not [IO.Path]::IsPathRooted($p)) { return }
    $R.Gen++; $R.Done = $false; $R.RapidoPronto = $false; $R.OnlineDone = $false
    $script:aplicou = @{}
    $script:silencioso = [bool]$Silencioso -and $null -ne $script:resLocal
    if (-not $script:silencioso) {
        $script:resLocal = $null; $script:resOnline = $null
        $ui.InstEstado.Text = '正在查找…'
        $ui.InstSelo.Background = Pincel '#2F3B4D'; $ui.InstEstado.Foreground = Pincel '#93A1B5'
        $ui.CachePipes.Text = '…'; $ui.CacheShaders.Text = '…'; $ui.CacheDriver.Text = '…'
        $ui.CacheShadersMb.Text = '已翻译着色器 · 读取中…'; $ui.CachePipesData.Text = '已就绪管线 · 读取中…'
    }
    Iniciar-Job $varredura @($R, $R.Gen, (Destino-Atual))
    if ($SemOnline -and $script:silencioso) { $script:aplicou.OnlineSemMudar = $true }
    else { Iniciar-Job $varreduraOnline @($R, $R.Gen, (Destino-Atual)) }
    $script:giro = 0
    $script:ultimaLeitura = Get-Date
    $timerCache.Start()
}
function Selo([string]$texto, [string]$fundo, [string]$cor) {
    $ui.InstEstado.Text = $texto; $ui.InstSelo.Background = Pincel $fundo; $ui.InstEstado.Foreground = Pincel $cor
}
# aviso de versão nova / recompilar: junta a parte local (Recompilar) com a online (commits novos)
function Mostrar-Aviso {
    $res = $script:resLocal; $o = $script:resOnline
    if (-not $res) { return }
    $usaPronto = $ui.ModoPronto.IsChecked -and $o -and $o.Pronto
    $rotulo = if ($ui.ModoPronto.IsChecked) { '更新' } else { '更新并编译' }
    if ($res.Git -and $o -and $o.Migrar) {
        $ui.AvisoTxt.Text = '{0} 内核换了代码地址。点“迁移”：选项、着色器和存档会一并保留。' -f [char]0x2191
        $ui.AvisoNovo.ToolTip = '内核改从新的代码仓库获取；不会删除任何内容。'
        $ui.AvisoNovo.Visibility = 'Visible'
        if (-not $S.Running) { $ui.BtnInstalar.Content = '迁移' }
    } elseif ($res.Git -and $usaPronto -and $res.Pronto -and [string]$res.Pronto.commit -ne $o.Pronto.Commit) {
        $ui.AvisoTxt.Text = '{0} 有新的 darner.exe：{1}（{2}）。点击更新。' -f [char]0x2191, $o.Pronto.Nome, $o.Pronto.Data.ToString('dd/MM HH:mm')
        $ui.AvisoNovo.ToolTip = '官方版本，已由 GitHub Actions 编译。'
        $ui.AvisoNovo.Visibility = 'Visible'
    } elseif ($res.Git -and $usaPronto -and $res.Pronto -and $o.Atras -ne 0) {
        $ui.AvisoTxt.Text = '{0} 官方代码有新提交；预编译的 darner.exe 通常 2 小时内发布。' -f [char]0x2191
        $ui.AvisoNovo.ToolTip = '想立刻使用，请选择“在本机编译”。'
        $ui.AvisoNovo.Visibility = 'Visible'
    } elseif ($res.Git -and $o -and $o.Atras -ne 0 -and -not ($usaPronto -and $res.Pronto)) {
        $ui.AvisoTxt.Text = if ($o.Atras -gt 0) {
            '{0} 内核有 {1} 个新提交（最新 {2}）。点击“{3}”。' -f [char]0x2191, $o.Atras, $o.NovoData.ToString('dd/MM HH:mm'), $rotulo
        } else { '{0} 内核有新版本。点击“{1}”。' -f [char]0x2191, $rotulo }
        $ui.AvisoNovo.ToolTip = if ($o.NovoMsg) { "最新提交：$($o.NovoMsg)" } else { $null }
        $ui.AvisoNovo.Visibility = 'Visible'
    } elseif ($res.Recompilar) {
        $ui.AvisoTxt.Text = '{0} 代码在上次编译后有更新。点击“{1}”。' -f [char]0x2191, $rotulo
        $ui.AvisoNovo.ToolTip = $null
        $ui.AvisoNovo.Visibility = 'Visible'
    } elseif ($o) { $ui.AvisoNovo.Visibility = 'Collapsed' }
    if ($res.Git) {
        $sub = if (-not $o) { '代码版本 · 正在联网检查' + @('.', '..', '...')[$script:giro % 3] }
               elseif (-not $o.Verificou) { '代码版本 · 未检测' }
               elseif ($o.Atras -eq 0) { '代码版本 · 最新' } else { '代码版本 · 有更新' }
        $ui.InstVersaoSub.Text = $sub
        $ui.InstVersao.ToolTip = (@($(if ($res.CommitData) { "Commit de $($res.CommitData)" }), $(if ($o -and $o.Release) { "最新发布版本：$($o.Release)" })) | Where-Object { $_ }) -join "`n"
    }
}
$timerCache = New-Object Windows.Threading.DispatcherTimer
$timerCache.Interval = [TimeSpan]::FromMilliseconds(250)
$timerCache.Add_Tick({
    $script:giro++
    # 1) parte rápida: botões, selo, versão local, opções do jogo
    if ($R.RapidoPronto -and -not $script:aplicou.Rapido) {
        $script:aplicou.Rapido = $true
        $res = $R.Rapido; $script:resLocal = $res
        # já instalado e com o atalho: libera Jogar e Abrir pasta sem precisar instalar de novo
        if (-not $S.Running) {
            $jc = Join-Path (Destino-Atual) 'jogar.cmd'
            $pronto = $res.Exe -and (Test-Path -LiteralPath $jc) -and $res.JogoExe -and (Test-Path -LiteralPath $res.JogoExe)
            $ui.BtnJogar.IsEnabled = [bool]$pronto
            $ui.BtnAbrir.IsEnabled = Test-Path -LiteralPath (Destino-Atual)
            if ($pronto) {
                $em = Exp-Instalada
                $ui.Status.Text = if ($em) { "可以开始游戏（实验版 $($em.nome)）。" } else { '可以开始游戏。' }
                $ui.Status.Foreground = Pincel '#57C891'
            }
        }
        if ($res.Git -and $res.Exe) {
            Selo '已安装' '#123524' '#57C891'
        } elseif ($res.Git) {
            Selo 'code downloaded, build pending' '#10382A' '#3ECD8F'
        } else {
            Selo 'new installation' '#2F3B4D' '#C9D3E0'
        }
        $rot = Texto-Botao
        if ($rot) { $ui.BtnInstalar.Content = $rot }
        $ui.InstVersao.Text = if ($res.Commit) { $res.Commit } else { '—' }
        $ui.InstVersaoSub.Text = if ($res.CommitData) { "代码版本 · $($res.CommitData)" } else { '代码版本' }
        $ui.InstExe.Text = if ($res.Exe) { $res.ExeData.ToString('dd/MM HH:mm') } else { '—' }
        $ui.InstExeSub.Text = if ($res.Exe) { "darner.exe · $(Fmt-Bytes $res.ExeB)" } else { 'darner.exe 已编译' }
        $expUso = Exp-Instalada
        if ($expUso -and $res.Exe) { $ui.InstExeSub.Text = "darner.exe · exp. $($expUso.nome)"; $ui.InstExeSub.Foreground = Pincel '#E7B24C' }
        else { $ui.InstExeSub.Foreground = Pincel '#93A1B5' }
        $ui.InstArq.Text = if ($res.Git) { ('{0}  /  {1}' -f $(if ($res.Nvidia) { 'DLSS ✓' } else { 'DLSS —' }), $(if ($res.Amd) { 'FSR ✓' } else { 'FSR —' })) } else { '—' }
        if ($res.JogoExe -and -not $ui.TxtJogo.Text.Trim()) { $ui.TxtJogo.Text = Split-Path $res.JogoExe }
        Mostrar-DX $res.Agility ([bool]$res.Exe)
        if ($res.Pronto -and -not $script:modoTocado) { $ui.ModoPronto.IsChecked = $true; $script:modoTocado = $false }
        if ($script:pastaOpcoes -ne (Destino-Atual)) { Carregar-Opcoes (Destino-Atual) }
    }
    # 2) online: commits novos (o indicador gira enquanto confere)
    if ($script:aplicou.Rapido -and -not $script:aplicou.Online -and $script:aplicou.OnlineSemMudar) {
        $script:aplicou.Online = $true; Mostrar-Aviso; Mostrar-Modo
    }
    if ($script:aplicou.Rapido -and -not $script:aplicou.Online) {
        if ($R.OnlineDone) {
            $script:aplicou.Online = $true; $script:resOnline = $R.Online; if ($ui.Erro.Text -like 'Ainda procurando*') { $ui.Erro.Visibility = 'Collapsed' }
            # achou darner.exe pronto: já marca 直接下载 (sem Git, Rust nem Visual Studio) se o usuário não escolheu na mão
            if ($R.Online -and $R.Online.Pronto -and -not $script:modoTocado) { $ui.ModoPronto.IsChecked = $true; $script:modoTocado = $false }
        }
        Mostrar-Aviso
        Mostrar-Modo
    }
    # 3) cache e pipelines
    if ($R.Done -and -not $script:aplicou.Cache) {
        $script:aplicou.Cache = $true
        $res = $R.Res
        $ui.CacheShaders.Text = '{0:N0}' -f $res.ShN
        $ui.CacheShadersMb.Text = "已翻译着色器 · $(Fmt-Bytes $res.ShB)"
        $ui.CacheDriver.Text = Fmt-Bytes $res.DxB
        if ($null -ne $res.Pipes) {
            $ui.CachePipes.Text = ('{0:N0}' -f $res.Pipes) + $(if ($res.Conhecidos) { (' / {0:N0}' -f $res.Conhecidos) } else { '' })
            $soUsados = $res.Conhecidos -and $res.Pipes -lt ($res.Conhecidos * 0.9)
            if ($res.Conhecidos -and $res.Faltam -eq 0 -and $soUsados) {
                $ui.CachePipesData.Text = '已就绪管线 · 仅已用到的'; $ui.CachePipes.Foreground = Pincel '#E7B24C'
                $ui.Preload.Content = '预编译着色器（全部管线）'
            } elseif ($res.Conhecidos -and $res.Faltam -eq 0) {
                $ui.CachePipesData.Text = '已就绪管线 · 完整'; $ui.CachePipes.Foreground = Pincel '#57C891'
                $ui.Preload.Content = '预编译着色器（已完整）'
            } elseif ($res.Pipes -gt 0) {
                $ui.CachePipesData.Text = ('已就绪管线 · 还差 {0:N0}' -f $res.Faltam); $ui.CachePipes.Foreground = Pincel '#E7B24C'
                $ui.Preload.Content = '预编译着色器（补齐缺失）'
            } else {
                $ui.CachePipesData.Text = '已就绪管线 · 未预编译'; $ui.CachePipes.Foreground = Pincel '#E7B24C'
                $ui.Preload.Content = '预编译着色器（避免卡顿）'
            }
            $ui.PipesBox.ToolTip = ('本 darner.exe 的已就绪管线，位于 {0}。驱动按程序路径缓存：换目录会重做。' -f $res.Placa)
        } else {
            $ui.CachePipes.Text = '—'; $ui.CachePipes.Foreground = Pincel '#E9EEF5'
            $ui.CachePipesData.Text = if ($res.Exe) { 'pipelines: sem resposta' } else { 'ready pipelines (after build)' }
            $ui.Preload.Content = '预编译着色器（避免卡顿）'
        }
    } elseif (-not $script:aplicou.Cache -and -not $script:silencioso) {
        $ui.CachePipesData.Text = '已就绪管线 · 读取中' + @('.', '..', '...')[$script:giro % 3]
    }
    if ($script:aplicou.Rapido -and $script:aplicou.Online -and $script:aplicou.Cache) { $timerCache.Stop() }
})
# ---------------------------------------------------------------------------- detecção do jogo (em segundo plano)
# Com o campo vazio: procura game_scarlett_master.exe nos discos (até 3 níveis de pasta).
# Com o campo preenchido: confere o exe e lê a versão no appxmanifest.xml (o VIctory pede 1.0.2.1).
$varreduraJogo = {
    param($JG, [int]$geracao, [string]$pasta, [string]$excluir)
    $res = @{ Pasta = ''; Versao = ''; Tamanho = 0; Procurou = $false }
    function Conferir([string]$p) {
        $exe = Join-Path $p 'game_scarlett_master.exe'
        if (-not (Test-Path -LiteralPath $exe)) { return $false }
        $res.Pasta = $p
        $res.Tamanho = (Get-Item -LiteralPath $exe).Length
        $man = Join-Path $p 'appxmanifest.xml'
        if (Test-Path -LiteralPath $man) {
            try { $res.Versao = ([xml](Get-Content -LiteralPath $man -Raw)).Package.Identity.Version } catch {}
        }
        return $true
    }
    if ($pasta) {
        [void](Conferir $pasta)
    } else {
        $res.Procurou = $true
        $pular = @('windows', 'program files', 'program files (x86)', 'programdata', '$recycle.bin', 'system volume information',
                   'appdata', 'recovery', 'perflogs', 'node_modules', '.git', 'target', 'msocache', 'onedrivetemp')
        $discos = [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }
        $achou = $false
        foreach ($d in $discos) {
            $fila = New-Object 'System.Collections.Generic.Queue[object]'
            $fila.Enqueue(@($d.RootDirectory.FullName, 0))
            while ($fila.Count -gt 0 -and -not $achou) {
                $item = $fila.Dequeue(); $dir = $item[0]; $nivel = $item[1]
                if ($excluir -and $dir.StartsWith($excluir, [StringComparison]::OrdinalIgnoreCase)) { continue }
                if (Conferir $dir) { $achou = $true; break }
                if ($nivel -ge 3) { continue }
                try {
                    foreach ($sub in [IO.Directory]::EnumerateDirectories($dir)) {
                        $nome = [IO.Path]::GetFileName($sub).ToLower()
                        if ($pular -notcontains $nome) { $fila.Enqueue(@($sub, $nivel + 1)) }
                    }
                } catch {}
            }
            if ($achou) { break }
        }
    }
    if ($JG.Gen -eq $geracao) { $JG.Res = $res; $JG.Done = $true }
}
$JG = [hashtable]::Synchronized(@{ Done = $false; Gen = 0 })
function Varrer-Jogo {
    $JG.Gen++; $JG.Done = $false
    $txt = $ui.TxtJogo.Text.Trim().Trim('"')
    $ui.JogoInfo.Text = if ($txt) { 'conferindo...' } else { 'procurando game_scarlett_master.exe nos discos...' }
    $ui.JogoInfo.Foreground = Pincel '#93A1B5'
    $excl = ''
    try { $excl = [IO.Path]::GetFullPath((Destino-Atual)) } catch {}
    $rs3 = [runspacefactory]::CreateRunspace(); $rs3.Open()
    $jj = [powershell]::Create(); $jj.Runspace = $rs3
    [void]$jj.AddScript($varreduraJogo.ToString()).AddArgument($JG).AddArgument($JG.Gen).AddArgument($txt).AddArgument($excl)
    [void]$jj.BeginInvoke()
    $timerJogo2.Start()
}
$timerJogo2 = New-Object Windows.Threading.DispatcherTimer
$timerJogo2.Interval = [TimeSpan]::FromMilliseconds(250)
$timerJogo2.Add_Tick({
    if (-not $JG.Done) { return }
    $timerJogo2.Stop()
    $jr = $JG.Res
    if ($jr.Pasta) {
        if ($jr.Procurou -and -not $ui.TxtJogo.Text.Trim()) {
            $script:preenchendoJogo = $true
            $ui.TxtJogo.Text = $jr.Pasta
            $script:preenchendoJogo = $false
        }
        $ver = if ($jr.Versao) { "version $($jr.Versao)" } else { 'unknown version' }
        $ui.JogoInfo.Text = '{0} game_scarlett_master.exe · {1} · {2}{3}' -f [char]0x2713, $ver, (Fmt-Bytes $jr.Tamanho), $(if ($jr.Procurou) { ' · 已自动找到' } else { '' })
        if ($jr.Versao -and $jr.Versao -ne '1.0.2.1') {
            $ui.JogoInfo.Text += ' · 内核要求 1.0.2.1'
            $ui.JogoInfo.Foreground = Pincel '#E7B24C'
        } else { $ui.JogoInfo.Foreground = Pincel '#57C891' }
    } elseif ($jr.Procurou) {
        $ui.JogoInfo.Text = '各磁盘未找到游戏：请选择你的游戏目录。'
        $ui.JogoInfo.Foreground = Pincel '#E7B24C'
    } else {
        $ui.JogoInfo.Text = '该目录下没找到 game_scarlett_master.exe。'
        $ui.JogoInfo.Foreground = Pincel '#EF6B61'
    }
})
$script:preenchendoJogo = $false
$timerJogo = New-Object Windows.Threading.DispatcherTimer
$timerJogo.Interval = [TimeSpan]::FromMilliseconds(700)
$timerJogo.Add_Tick({ $timerJogo.Stop(); Varrer-Jogo })
$ui.TxtJogo.Add_TextChanged({ if (-not $script:preenchendoJogo) { $timerJogo.Stop(); $timerJogo.Start() } })

# reler quando a pasta mudar (espera o usuário parar de digitar)
$timerPasta = New-Object Windows.Threading.DispatcherTimer
$timerPasta.Interval = [TimeSpan]::FromMilliseconds(700)
$timerPasta.Add_Tick({ $timerPasta.Stop(); Varrer-Pasta })
$ui.TxtPasta.Add_TextChanged({ $timerPasta.Stop(); $timerPasta.Start() })

# ---------------------------------------------------------------------------- eventos simples
$ui.LinkUp.Add_MouseLeftButtonUp({ Start-Process $Upstream })
function Escolher-Pasta([Windows.Controls.TextBox]$Campo, [string]$Descricao) {
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = $Descricao
    if ($Campo.Text -and (Test-Path $Campo.Text)) { $d.SelectedPath = $Campo.Text }
    if ($d.ShowDialog() -eq 'OK') { $Campo.Text = $d.SelectedPath }
}
$ui.BtnPasta.Add_Click({ Escolher-Pasta $ui.TxtPasta '安装位置' })
$ui.BtnJogo.Add_Click({ Escolher-Pasta $ui.TxtJogo '你的游戏转储目录（含 game_scarlett_master.exe）' })
$limparErro = { $ui.Erro.Visibility = 'Collapsed' }
$ui.TxtPasta.Add_TextChanged($limparErro)
$ui.TxtJogo.Add_TextChanged($limparErro)

# ============================================================================ trabalho (em segundo plano)
$worker = {
    param($S)
    $ErrorActionPreference = 'Continue'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $C = $S.Config
    function Log([string]$t, [string]$k = 'info') { $S.Queue.Enqueue(@($k, $t)) }
    function Etapa([int]$i, [string]$st) { $S.Steps[$i] = $st }
    function Falhar([string]$t) { throw $t }
    ${function:Escrever-Jogar} = [scriptblock]::Create($S.FnJogar)
    . ([scriptblock]::Create($S.Comum))
    # leva um repositório do VIctory-NVIDIA (GitHub, fora do ar) ao Darner no GTA Hub, sem apagar target, SDKs nem opções
    function Migrar-Origem([string]$d) {
        $url = (git -C $d remote get-url origin 2>$null) -join ''
        if ($url -match 'git\.gtahub\.st/TrustNo1/Darner') { return $false }
        Log 'Darner: switching the code origin to GTA Hub...'
        if ($url) { Rodar 'git' "-C `"$d`" remote set-url origin $($S.UpGit)" | Out-Null }
        else { Rodar 'git' "-C `"$d`" remote add origin $($S.UpGit)" | Out-Null }
        if ((Rodar 'git' "-C `"$d`" fetch --progress origin main") -ne 0) { Falhar 'git fetch from GTA Hub failed.' }
        if ((Rodar 'git' "-C `"$d`" checkout -f -B main origin/main") -ne 0) { Falhar 'git checkout of Darner failed.' }
        Rodar 'git' "-C `"$d`" branch --set-upstream-to=origin/main main" | Out-Null
        Log 'Code migrated to Darner (GTA Hub)' 'ok'
        return $true
    }
    function Atualizar-Path {
        $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                    [Environment]::GetEnvironmentVariable('Path', 'User') + ";$env:USERPROFILE\.cargo\bin"
    }
    function Tem([string]$n) {
        if ($n -eq 'winget') {
            if ($script:WingetExe -and (Test-Path -LiteralPath $script:WingetExe)) {
                $d = Split-Path -Parent $script:WingetExe
                if ($d -and -not (($env:Path -split ';') -contains $d)) { $env:Path = $d + ';' + $env:Path }
                return $true
            }
        }
        [bool](Get-Command $n -ErrorAction SilentlyContinue)
    }
    # Executa um programa, mandando cada linha (stdout + stderr) para o log
    function Rodar([string]$exe, [string]$argumentos, [string]$pasta = $null) {
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = "$env:SystemRoot\System32\cmd.exe"
        $psi.Arguments = "/d /s /c `"`"$exe`" $argumentos 2>&1`""
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
        if ($pasta) { $psi.WorkingDirectory = $pasta }
        $p = [Diagnostics.Process]::Start($psi)
        $S.Proc = $p
        $script:saida = New-Object Collections.Generic.List[string]
        while ($null -ne ($l = $p.StandardOutput.ReadLine())) {
            $l = $l -replace '\x1b\[[0-9;]*[A-Za-z]', ''
            # spinner e barras de progresso do winget: milhares de linhas inúteis no log
            if ($l -match '^[\s\-\\|/]*$') { continue }
            if ($l -match '^[\s\u2588\u2592\u2593\u2591]+$') { continue }
            if ($l -match '^[\s\u2588\u2592\u2593\u2591]+[\d.]+ [KM]B / [\d.]+ [KM]B\s*$') { continue }
            if ($l.Trim()) { Log ('  ' + $l) 'out'; $script:saida.Add($l) }
        }
        $p.WaitForExit()
        $S.Proc = $null
        return $p.ExitCode
    }
    function Msvc {
        $vsw = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
        if (-not (Test-Path $vsw)) { return $null }
        $r = & $vsw -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
        if ($r) { return ($r | Select-Object -First 1) } else { return $null }
    }
    # Download retomável com o curl do Windows: o Invoke-WebRequest do PowerShell é lento,
    # não retoma o que já veio e não tem espelho para o GitHub.
    function Baixar-Arquivo([string]$url, [string]$destino, [string]$rotulo = '') {
        $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
        if (-not (Test-Path -LiteralPath $curl)) { $curl = '' }
        $fontes = @($url)
        if ($url -match '^https://(github\.com|objects\.githubusercontent\.com|raw\.githubusercontent\.com)/') { $fontes += ('https://gh-proxy.com/' + $url) }
        if ($curl -and $fontes.Count -gt 1) {
            # sonda as origens por 5 s e começa pela mais rápida: o GitHub direto costuma entregar quase nada aqui
            $melhor = $null; $melhorV = -1
            foreach ($u in $fontes) {
                $v = 0
                try { $v = [double](& $curl -sL -r 0-262143 --max-time 5 -o NUL -w '%{speed_download}' $u 2>$null) } catch { $v = 0 }
                if ($v -gt $melhorV) { $melhorV = $v; $melhor = $u }
            }
            if ($melhor) { $fontes = @($melhor) + @($fontes | Where-Object { $_ -ne $melhor }) }
        }
        if ($curl) {
            foreach ($u in $fontes) {
                $t0 = Get-Date
                $arg = @('-L', '--fail', '--retry', '3', '--retry-delay', '2', '--retry-all-errors', '-C', '-',
                         '--connect-timeout', '20', '--speed-limit', '51200', '--speed-time', '20',
                         '-A', 'Victory-CN-Launcher', '-o', $destino, $u)
                & $curl @arg 2>$null | Out-Null
                if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $destino)) {
                    if ($rotulo) { Log ("  {0}: {1:N1} MB em {2:N0}s" -f $rotulo, ((Get-Item -LiteralPath $destino).Length / 1MB), (((Get-Date) - $t0).TotalSeconds)) 'ok' }
                    return
                }
                Log ("  {0}: falhou (curl {1}), tentando outra origem..." -f $u, $LASTEXITCODE) 'warn'
            }
        }
        for ($i = 1; $i -le 3; $i++) {
            try {
                Invoke-WebRequest -Uri $url -OutFile $destino -UseBasicParsing -TimeoutSec 900 -Headers @{ 'User-Agent' = 'Victory-CN-Launcher' }
                return
            } catch {
                Remove-Item -LiteralPath $destino -Force -ErrorAction SilentlyContinue
                if ($i -eq 3) { throw }
                Start-Sleep -Seconds (2 * $i)
            }
        }
    }
    # Ferramenta que falta: pelo winget; sem winget (comum no Windows 10) ou se ele falhar,
    # baixa do site oficial, confere a assinatura digital e instala sem janelas.
    function Instalar-Ferramenta([string]$nome, [string]$id, [string]$extra, [scriptblock]$url, [string]$arqNome, [string]$silencioso, [string]$urlSha = '') {
        if ((Tem 'winget') -and -not $C.SemWinget) {
            Log "Installing $nome via winget (Windows may ask for confirmation)..."
            $c = Rodar 'winget' "install --id $id -e --source winget --accept-package-agreements --accept-source-agreements $extra"
            if ($c -eq 0 -or $c -eq -1978335189) { Atualizar-Path; return }
            $motivo = Erro-Conhecido (($script:saida -join ' ') + " $c")
            if ($motivo -eq 'not enough disk space') { Falhar "could not install ${nome}: not enough disk space. Free space on C: (Visual Studio C++ takes about 7 GB) and try again." }
            Log "winget could not install $nome (exit code $c$(if ($motivo) { ": $motivo" })): downloading from the official site..." 'warn'
        } else {
            Log "winget not found (common on Windows 10): downloading $nome from the official site..."
        }
        $pasta = Join-Path $env:TEMP 'victory-ferramentas'
        New-Item -ItemType Directory -Force $pasta | Out-Null
        $arq = Join-Path $pasta $arqNome
        try {
            $u = & $url
            Log "  $u"
            Baixar-Arquivo $u $arq $nome
        } catch { Falhar "could not download $nome ($($_.Exception.Message)). Install it manually and reopen the installer." }
        Log ("  {0} ({1:N1} MB)" -f $arqNome, ((Get-Item $arq).Length / 1MB))
        if ($urlSha) {
            # sem assinatura digital (o rustup-init.exe não é assinado): confere o SHA-256 publicado pelo próprio site
            $esperado = ''
            try {
                $w = (Invoke-WebRequest -Uri $urlSha -UseBasicParsing -TimeoutSec 30).Content
                if ($w -is [byte[]]) { $w = [Text.Encoding]::ASCII.GetString($w) }
                $esperado = ($w.Trim() -split '\s+')[0].ToUpper()
            } catch {}
            $tem = (Get-FileHash $arq -Algorithm SHA256).Hash
            if (-not $esperado -or $tem -ne $esperado) { Falhar "Downloaded $nome does not match the official SHA-256: installation cancelled." }
            Log "  SHA-256 matches the published value ($($tem.Substring(0, 12))...)" 'ok'
        } else {
            $sig = Get-AuthenticodeSignature -FilePath $arq
            if ($sig.Status -ne 'Valid') { Falhar "Downloaded $nome has no valid digital signature ($($sig.Status)): installation cancelled." }
            Log ("  assinado por: {0}" -f ($sig.SignerCertificate.Subject -replace '^CN="?([^,"]+)"?.*', '$1')) 'ok'
        }
        Log "Instalando $nome (sem janelas, pode demorar)..."
        $c = Rodar $arq $silencioso $pasta
        if ($c -ne 0 -and $c -ne 3010) {
            $motivo = Erro-Conhecido "$c"
            Falhar "the $nome installer exited with code $c$(if ($motivo) { " ($motivo)" })."
        }
        if ($c -eq 3010) { Log "$nome pede reiniciar o PC no fim (pode continuar agora)." 'warn' }
        Atualizar-Path
    }
    # espaço livre: falha logo no começo, em vez de o Visual Studio ou a build falharem no meio
    function Livre-GB([string]$caminho) {
        try { [math]::Round((New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($caminho))).AvailableFreeSpace / 1GB, 1) } catch { -1 }
    }
    function Conferir-Espaco {
        $precisa = @{}
        function Somar([string]$caminho, [double]$gb, [string]$porque) {
            $u = ([IO.Path]::GetPathRoot($caminho)).ToUpper()
            if (-not $precisa[$u]) { $precisa[$u] = @{ GB = 0; Itens = @() } }
            $precisa[$u].GB += $gb; $precisa[$u].Itens += $porque
        }
        $semExe = -not (Test-Path (Caminho-Exe $C.Destino))
        if ($C.Pronto) { Somar $C.Destino 0.5 'ready darner.exe and code' }
        elseif (-not $C.Exp) {
            if (-not (Msvc)) { Somar ${env:ProgramFiles(x86)} 7 'Visual Studio C++' }
            if ($semExe) { Somar $C.Destino 4 'build' } else { Somar $C.Destino 1 'build' }
        }
        $sh = Join-Path (Pasta-Dados) 'cache\shaders'
        if ($C.Preload -and -not (Test-Path $sh)) { Somar $env:LOCALAPPDATA 6 'shaders' }
        foreach ($u in $precisa.Keys) {
            $livre = Livre-GB $u
            if ($livre -ge 0 -and $livre -lt $precisa[$u].GB) {
                Falhar ("not enough disk space on {0}: {1} GB free, install needs about {2} GB ({3}). Free some space and try again." -f $u.TrimEnd('\'), $livre, $precisa[$u].GB, ($precisa[$u].Itens -join ', '))
            }
            Log ("Disk {0}: {1} GB free (needs about {2} GB)" -f $u.TrimEnd('\'), $livre, $precisa[$u].GB) 'ok'
        }
    }
    # códigos de saída conhecidos dos instaladores (Visual Studio e outros)
    function Erro-Conhecido([string]$texto) {
        if ($texto -match '2147942512|0x80070070|-2147024784') { return 'not enough disk space' }
        if ($texto -match '\b1602\b') { return 'installation cancelled' }
        if ($texto -match '\b1618\b') { return 'another Windows installation is running: wait for it to finish' }
        return $null
    }
    $urlGit = {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/git-for-windows/git/releases/latest' -Headers @{ 'User-Agent' = 'Victory-CN-Launcher' } -TimeoutSec 30
        ($rel.assets | Where-Object { $_.name -match '^Git-[\d.]+-64-bit\.exe$' } | Select-Object -First 1).browser_download_url
    }
    $urlRust = { 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe' }
    $urlVs = { 'https://aka.ms/vs/17/release/vs_BuildTools.exe' }

    $atual = -1
    try {
        $dest = $C.Destino
        New-Item -ItemType Directory -Force $C.Pasta | Out-Null
        Atualizar-Path

        Conferir-Espaco

        # 1. ferramentas
        $atual = 0
        if ($C.Exp -or $C.Pronto) { Etapa 0 'off'; Log 'darner.exe already built: no Git, Rust or Visual Studio needed' 'ok' }
        else {
        Etapa 0 'run'
        # o toolchain do Rust vem da static.rust-lang.org: no primeiro uso é o maior gargalo depois do VS
        if (-not $env:RUSTUP_DIST_SERVER) { $env:RUSTUP_DIST_SERVER = 'https://rsproxy.cn' }
        if (-not $env:RUSTUP_UPDATE_ROOT) { $env:RUSTUP_UPDATE_ROOT = 'https://rsproxy.cn/rustup' }
        if (Tem 'git') { Log "Git: $((git --version) -join ' ')" 'ok' } else { Instalar-Ferramenta 'Git' 'Git.Git' '' $urlGit 'git-instalador.exe' '/VERYSILENT /NORESTART /NOCANCEL /SP- /SUPPRESSMSGBOXES'; if (-not (Tem 'git')) { Falhar 'Git installed but not found. Reopen the installer.' } }
        if (Tem 'rustup') { Log "Rust: $((rustup --version 2>$null) | Select-Object -First 1)" 'ok' } else { Instalar-Ferramenta 'Rust (rustup)' 'Rustlang.Rustup' '' $urlRust 'rustup-init.exe' '-y --profile minimal --default-toolchain stable' 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe.sha256'; if (-not (Tem 'rustup')) { Falhar 'Rust installed but not found. Reopen the installer.' } }
        $m = Msvc
        if ($m) { Log "MSVC (C++): $m" 'ok' } else {
            Log 'Visual Studio Build Tools with C++ (about 2 GB)...'
            Instalar-Ferramenta 'VS Build Tools 2022' 'Microsoft.VisualStudio.2022.BuildTools' '--override "--quiet --wait --norestart --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22621"' $urlVs 'vs_BuildTools.exe' '--quiet --wait --norestart --nocache --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22621'
            if (-not (Msvc)) { Falhar 'C++ compiler not found after installation. Restart the PC and run again.' }
            Log 'MSVC installed' 'ok'
        }
        Etapa 0 'ok'
        }
        $S.Progress += $C.Pesos[0]

        # 2. código
        $atual = 1; Etapa 1 'run'
        $marcaPronto = Join-Path $dest 'build-oficial.json'
        $temGit = (Test-Path (Join-Path $dest '.git')) -and (Tem 'git')
        if ($C.Pronto) {
            $P = $C.Pronto
            $tmp = Join-Path $env:TEMP 'Instalador-VIctory-pronto'
            New-Item -ItemType Directory -Force $tmp | Out-Null
            if ($temGit) {
                [void](Migrar-Origem $dest)
                $exe = Caminho-Exe $dest
                # pasta com git (compilada antes): leva o código ao commit do exe pronto e troca só o exe
                $mud = git -C $dest status --porcelain --untracked-files=no
                if ($mud) { Log 'Repository has local changes: code left as is.' 'warn' }
                else {
                    Log "Moving the code to the ready darner.exe commit ($($P.Nome))..."
                    Rodar 'git' "-C `"$dest`" fetch origin main" | Out-Null
                    if ((Rodar 'git' "-C `"$dest`" merge --ff-only $($P.Commit)") -ne 0 -and (Rodar 'git' "-C `"$dest`" checkout -f -B main $($P.Commit)") -ne 0) { Log 'Could not move the code to that commit: scripts may not match the exe.' 'warn' }
                }
                $novo = Join-Path $tmp "victory-$($P.Nome).exe"
                Log ("Downloading ready darner.exe {0} ({1:N0} MB)..." -f $P.Nome, ($P.Bytes / 1MB))
                Baixar-Arquivo $P.ExeUrl $novo 'darner.exe'
                if ((Get-FileHash $novo -Algorithm SHA256).Hash -ne $P.ExeHash.ToUpper()) { Falhar 'downloaded darner.exe does not match the published SHA-256.' }
                Log 'SHA-256 do darner.exe conferido' 'ok'
                New-Item -ItemType Directory -Force (Split-Path $exe) | Out-Null
                if (Test-Path $exe) {
                    $velho = "$exe.trocar"
                    if (Test-Path $velho) { Remove-Item $velho -Force }
                    Rename-Item $exe (Split-Path $velho -Leaf)
                    try { Copy-Item $novo $exe -Force } catch { Rename-Item $velho (Split-Path $exe -Leaf); throw }
                    Remove-Item $velho -Force -ErrorAction SilentlyContinue
                } else { Copy-Item $novo $exe -Force }
            } else {
                # sem git: o zip da versão pronta traz o código daquele commit e o exe em target\release
                $zip = Join-Path $tmp "pronto-$($P.Nome).zip"
                Log "Downloading ready Darner $($P.Nome) (code + exe)..."
                Baixar-Arquivo $P.ZipUrl $zip 'pacote pronto'
                if ($P.ZipHash -and (Get-FileHash $zip -Algorithm SHA256).Hash -ne $P.ZipHash.ToUpper()) { Falhar 'downloaded package does not match the published SHA-256.' }
                $ext = Join-Path $tmp "pronto-$($P.Nome)"
                if (Test-Path $ext) { Remove-Item $ext -Recurse -Force }
                Expand-Archive -Path $zip -DestinationPath $ext -Force
                if ((Get-FileHash (Caminho-Exe $ext) -Algorithm SHA256).Hash -ne $P.ExeHash.ToUpper()) { Falhar 'the exe in the package does not match the published SHA-256.' }
                Log 'SHA-256 do pacote e do darner.exe conferidos' 'ok'
                New-Item -ItemType Directory -Force $dest | Out-Null
                # por cima: o que é seu (victory-settings.txt, nvidia-sdk, amd-sdk, D3D12, jogar.*) não vem no zip e fica
                Copy-Item -Path (Join-Path $ext '*') -Destination $dest -Recurse -Force
                Remove-Item $ext -Recurse -Force -ErrorAction SilentlyContinue
            }
            [IO.File]::WriteAllText($marcaPronto, $P.Json)
            if (Test-Path (Join-Path $dest 'build-exp.json')) { Remove-Item (Join-Path $dest 'build-exp.json') -Force }
            Log "Code version: $($P.Nome) (ready darner.exe, official)" 'ok'
        } elseif ($C.Exp) {
            # a build experimental troca só o victory.exe da instalação oficial: código, arquivos e preload ficam
            if (-not ((Test-Path (Join-Path $dest '.git')) -or (Test-Path $marcaPronto)) -or -not (Test-Path (Caminho-Exe $dest))) {
                Falhar "install the official version first (Install tab): the experimental build uses the same folder, $dest."
            }
            $cab = if ($temGit) { (git -C $dest rev-parse HEAD 2>$null) -join '' } else { try { [string](Get-Content $marcaPronto -Raw | ConvertFrom-Json).commit } catch { '' } }
            if ($cab -and $C.Exp.BaseInteira -and $cab -ne $C.Exp.BaseInteira) {
                Log "The official code in this folder ($($cab.Substring(0,7))) is not the build base ($($C.Exp.Base)): scripts may not match the exe." 'warn'
            } else { Log "Official code at the build base ($($C.Exp.Base))" 'ok' }
        } elseif (Test-Path (Join-Path $dest '.git')) {
            $mud = git -C $dest status --porcelain --untracked-files=no
            if (Migrar-Origem $dest) { }
            elseif ($mud) { Log 'Repository has local changes: update skipped so nothing is lost.' 'warn' }
            else {
                Log 'Atualizando o Darner...'
                Rodar 'git' "-C `"$dest`" pull --ff-only" | Out-Null
            }
        } elseif (Test-Path $marcaPronto) {
            # instalada pelo zip (sem git) e agora vai compilar: a pasta vira um repositório, sem perder o que é seu
            Log 'Turning the folder (installed ready) into a git repository to build...'
            Rodar 'git' "-C `"$dest`" init -q" | Out-Null
            Rodar 'git' "-C `"$dest`" remote add origin $($S.UpGit)" | Out-Null
            if ((Rodar 'git' "-C `"$dest`" fetch --progress origin main") -ne 0) { Falhar 'git fetch failed.' }
            if ((Rodar 'git' "-C `"$dest`" checkout -f -B main origin/main") -ne 0) { Falhar 'git checkout failed.' }
            Rodar 'git' "-C `"$dest`" branch --set-upstream-to=origin/main main" | Out-Null
        } else {
            Log "Baixando o Darner (GTA Hub) em $dest..."
            if ((Rodar 'git' "clone --progress $($S.UpGit) `"$dest`"") -ne 0) { Falhar 'git clone failed.' }
        }
        if (-not $C.Pronto) { Log ("代码版本：" + ((git -C $dest log -1 --format='%h %ad %s' --date=short) -join '')) 'ok' }
        Etapa 1 'ok'; $S.Progress += $C.Pesos[1]

        # 3. NVIDIA e AMD
        $atual = 2; Etapa 2 'run'
        if ($C.Dlss -ne 'off' -or $C.Fg -eq 'dlss') {
            $sl = Join-Path $dest 'nvidia-sdk\Streamline\bin\x64\sl.interposer.dll'
            if (Test-Path $sl) { Log 'NVIDIA Streamline (DLSS) already downloaded' 'ok' } else {
                Log 'NVIDIA Streamline, do GitHub oficial NVIDIA-RTX/Streamline (~70 MB)...'
                Rodar 'powershell' "-NoProfile -ExecutionPolicy Bypass -File `"$dest\scripts\get-nvidia-sdks.ps1`"" | Out-Null
                if (Test-Path $sl) { Log 'NVIDIA Streamline downloaded' 'ok' } else { Log 'Streamline not downloaded: the game runs without DLSS.' 'warn' }
            }
        }
        if ($C.Fg -eq 'fsr') {
            $bin = Join-Path $dest 'amd-sdk\FidelityFX\bin'
            $fsr = Join-Path $dest 'scripts\get-amd-fsr.ps1'
            Log 'AMD FSR 3, do GitHub oficial GPUOpen-LibrariesAndSDKs/FidelityFX-SDK (~30 MB)...'
            if (Test-Path $fsr) { Rodar 'powershell' "-NoProfile -ExecutionPolicy Bypass -File `"$fsr`" -To `"$bin`"" | Out-Null }
            else {
                $base = 'https://raw.githubusercontent.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/v2.4.0/Kits/FidelityFX'
                $arqs = [ordered]@{
                    'amd_fidelityfx_loader_dx12.dll'          = 'E2191D3C0828BE45EB8AFFD4E3EC0378F2293ADC345B772A7170EDCF3B021ECB'
                    'amd_fidelityfx_framegeneration_dx12.dll' = 'E6843252F58B0341A0D80F6A20BC0D840643EE95BC48C22CAC08745344577BB6'
                }
                New-Item -ItemType Directory -Force $bin | Out-Null
                foreach ($n in $arqs.Keys) {
                    $alvo = Join-Path $bin $n
                    if ((Test-Path $alvo) -and (Get-FileHash $alvo -Algorithm SHA256).Hash -eq $arqs[$n]) { continue }
                    Baixar-Arquivo "$base/signedbin/$n" "$alvo.part" $n
                    if ((Get-FileHash "$alvo.part" -Algorithm SHA256).Hash -ne $arqs[$n]) { Remove-Item "$alvo.part" -Force; Falhar "$n does not match the expected SHA-256." }
                    Move-Item "$alvo.part" $alvo -Force
                }
            }
            $dlls = @(Get-ChildItem $bin -Filter 'amd_fidelityfx_*_dx12.dll' -ErrorAction SilentlyContinue)
            if ($dlls.Count -ge 2) {
                $ruim = $dlls | Where-Object { (Get-AuthenticodeSignature $_.FullName).Status -ne 'Valid' }
                if ($ruim) { Falhar "invalid digital signature in: $($ruim.Name -join ', ')" }
                Log 'AMD FSR 3: DLLs with a valid AMD digital signature' 'ok'
            } else { Log 'FSR 3 DLLs not found: frame generation stays off.' 'warn' }
        }
        Etapa 2 'ok'; $S.Progress += $C.Pesos[2]

        # 4. build
        $atual = 3
        if (-not $C.Pronto) { Etapa 3 'run' }
        $exe = Caminho-Exe $dest
        $marca = Join-Path $dest 'build-exp.json'
        $copiaOficial = $exe -replace '\.exe$', '-oficial.exe'
        if ($C.Pronto) {
            # victory.exe pronto já foi posto na etapa 2
        } elseif ($C.Exp) {
            $E = $C.Exp
            $tmp = Join-Path $env:TEMP 'Instalador-VIctory-exp'
            New-Item -ItemType Directory -Force $tmp | Out-Null
            $novo = Join-Path $tmp "victory-$($E.Nome).exe"
            Log "Baixando o darner.exe da build experimental $($E.Nome) (~11 MB)..."
            Baixar-Arquivo $E.ExeUrl $novo 'darner.exe'
            if ((Get-FileHash $novo -Algorithm SHA256).Hash -ne $E.ExeHash.ToUpper()) { Falhar 'downloaded darner.exe does not match the build SHA-256.' }
            Log 'SHA-256 do darner.exe conferido' 'ok'
            # guarda o oficial uma vez (enquanto ele está no lugar), para o "恢复官方版"
            if (-not (Test-Path $marca)) { Copy-Item $exe $copiaOficial -Force; Log 'darner.exe oficial guardado em target\release\darner-oficial.exe' 'ok' }
            $velho = "$exe.trocar"
            if (Test-Path $velho) { Remove-Item $velho -Force }
            Rename-Item $exe (Split-Path $velho -Leaf)
            try { Copy-Item $novo $exe -Force } catch { Rename-Item $velho (Split-Path $exe -Leaf); throw }
            Remove-Item $velho -Force -ErrorAction SilentlyContinue
            [IO.File]::WriteAllText($marca, $E.Json)
            Log "darner.exe replaced by experimental build $($E.Nome): build skipped" 'ok'
        } else {
            if (Test-Path $marca) {
                # havia uma build experimental: sem o exe, o cargo refaz o oficial
                Remove-Item $exe -Force -ErrorAction SilentlyContinue
                Remove-Item $marca -Force
                Log 'Reverting to the official version: the experimental darner.exe will be replaced by the build.' 'warn'
            }
            if (Test-Path $marcaPronto) { Remove-Item $marcaPronto -Force; Log 'The ready darner.exe will be replaced by the one built on this PC.' }
            Log "Compilando o $(Split-Path $exe -Leaf) (a primeira vez leva alguns minutos)..."
            $cod = Rodar 'cargo' "build --release --locked -p $(Nome-Projeto $dest)" $dest
            if ($cod -ne 0 -or -not (Test-Path $exe)) { Falhar "build failed (exit code $cod). See the log above." }
            Log ("{0} ready ({1:N1} MB)" -f (Split-Path $exe -Leaf), ((Get-Item $exe).Length / 1MB)) 'ok'
        }
        # Windows 10: o Direct3D 12 do sistema para no Shader Model 6.5 e os shaders traduzidos exigem 6.6.
        # O projeto usa então o runtime mais novo da Microsoft (Agility SDK, D3D12Core.dll) numa pasta D3D12
        # ao lado do victory.exe. No Windows 11 o do sistema já serve.
        if ($C.Build -lt 22000) {
            $d3d = Join-Path $dest 'target\release\D3D12\D3D12Core.dll'
            $script = Join-Path $dest 'scripts\get-d3d12.ps1'
            if (Test-Path $d3d) { Log 'Microsoft Direct3D 12 (Agility SDK) is already next to darner.exe' 'ok' }
            elseif (Test-Path $script) {
                Log 'Windows 10: downloading Microsoft Direct3D 12 (Agility SDK, ~22 MB, nuget.org)...'
                Rodar 'powershell' "-NoProfile -ExecutionPolicy Bypass -File `"$script`"" | Out-Null
                if (Test-Path $d3d) { Log 'Microsoft Direct3D 12 installed into target\release\D3D12' 'ok' }
                else { Log 'Could not download Microsoft Direct3D 12: on Windows 10 the game will not start without it.' 'warn' }
            } else { Log 'This Darner version lacks scripts\get-d3d12.ps1: update the code to run on Windows 10.' 'warn' }
        }
        Etapa 3 $(if ($C.Pronto) { 'off' } else { 'ok' }); $S.Progress += $C.Pesos[3]

        # 5. shaders
        $atual = 4
        if ($C.ExeJogo -and $C.Preload) {
            Etapa 4 'run'
            Log 'Preparing shaders (preload of all pipelines). May take 30 min or more; if closed, it resumes where it stopped.'
            # O VIctory novo prepara só os pipelines da última sessão quando ela deixou a lista
            # (early-pipelines.txt): --all prepara todos. A biblioteca não é reduzida no fim
            # (VICTORY_LIBRARY_KEEP_MB=0), como a opção "保留全部管线".
            if ([string]$C.Opcoes -match '(?m)^VICTORY_LIBRARY_KEEP_MB=(.*?)\s*$' -and $Matches[1]) { $env:VICTORY_LIBRARY_KEEP_MB = $Matches[1] }
            $cod = Rodar $exe "preload --all `"$($C.Jogo)`"" $dest
            if ($cod -ne 0 -and (($script:saida -join ' ') -match "unexpected argument|unknown (option|argument)|found argument '--all'")) {
                Log 'This darner.exe does not support --all (old version): normal preload.' 'warn'
                $cod = Rodar $exe "preload `"$($C.Jogo)`"" $dest
            }
            # o que a saída do preload diz
            foreach ($l in $script:saida) {
                if ($l -match '(\d+) shaders in the cache, (\d+) do not translate') {
                    $tot = [int]$Matches[1]; $nao = [int]$Matches[2]
                    if ($nao -gt 1000 -or $nao -gt $tot * 0.05) {
                        Log "$nao of $tot shaders failed to translate (normally ~240). Check the game version; if the shader cache came from another PC, delete %LOCALAPPDATA%\darner\cache\shaders and run again." 'warn'
                    }
                }
                if ($l -match '^\s*0 pipelines known') {
                    Log '还没有已知管线：预编译只能准备游戏已用过的部分。先玩一次（几分钟），再勾选“预编译着色器”重新安装。' 'warn'
                }
            }
            if ($cod -eq 0) { Log 'Preload finished' 'ok'; Etapa 4 'ok' } else {
                Log "Preload finished with code $cod; you can run it again." 'warn'
                Log 'If "Shader Model 6.6" appears: on Windows 10 Microsoft Direct3D 12 is missing (run the install again to download it); on Windows 11, update the NVIDIA driver.' 'warn'
                Etapa 4 'fail'
            }
        } else { Etapa 4 'skip' }
        $S.Progress += $C.Pesos[4]

        # 6. opções e atalho
        $atual = 5; Etapa 5 'run'
        $arqOp = Arq-Opcoes $dest -Gravar
        [IO.File]::WriteAllText($arqOp, (Texto-Para $dest $C.Opcoes))
        Log "Game options written to $(Split-Path $arqOp -Leaf) (same as F1)" 'ok'
        if ($C.ExeJogo) {
            Escrever-Jogar $dest $C.ExeJogo
            Log "Shortcut created: $(Join-Path $dest 'jogar.cmd')" 'ok'
        } else { Log 'No game folder: the jogar.cmd shortcut was not created.' 'warn' }
        Etapa 5 'ok'
        $S.Progress = 100

        Log ''
        Log 'NVIDIA App > 图形 > 全局设置：把“DLSS 覆盖 - 超分辨率模式”设为' 'warn'
        Log '为“使用 3D 应用程序设置”（覆盖会导致 Series S 上 DLSS 失效）。' 'warn'
        if ($C.Serie -eq 20 -or $C.Serie -eq 30) { Log 'If the game offers "MFG Unlocker", answer no and use FSR 3.' }
        $S.Ok = $true
    } catch {
        if ($atual -ge 0) { Etapa $atual 'fail' }
        Log ("Erro: " + $_.Exception.Message) 'err'
        $S.Error = $_.Exception.Message
    } finally {
        $S.Done = $true
    }
}

# ============================================================================ iniciar / acompanhar
$S = [hashtable]::Synchronized(@{})
$S.Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
$S.Steps = New-Object 'string[]' 6
$S.Progress = 0
$S.Done = $false
$S.Running = $false
$logArquivo = $null

function Validar {
    $p = $ui.TxtPasta.Text.Trim().Trim('"')
    if (-not $p -or -not [IO.Path]::IsPathRooted($p)) { return 'Choose the install folder (full path, e.g. D:\GTA6\Darner).' }
    $j = $ui.TxtJogo.Text.Trim().Trim('"')
    if ($j) {
        if (-not (Test-Path (Join-Path $j 'game_scarlett_master.exe'))) { return 'game_scarlett_master.exe not found in that game folder.' }
        $destino = [IO.Path]::GetFullPath((Pasta-Proj $p)).TrimEnd('\') + '\'
        if (([IO.Path]::GetFullPath($j).TrimEnd('\') + '\').StartsWith($destino, [StringComparison]::OrdinalIgnoreCase)) {
            return '游戏目录不能放在安装目录里面。'
        }
    }
    return $null
}

function Iniciar-Instalacao($exp) {
    if ($S.Running) { return }
    $erro = Validar
    if ($erro) { $ui.Erro.Text = $erro; $ui.Erro.Visibility = 'Visible'; return }
    Salvar-Estado
    $p = $ui.TxtPasta.Text.Trim().Trim('"')
    $j = $ui.TxtJogo.Text.Trim().Trim('"')
    $frames = Valor-Opcao 'VICTORY_MENU_FRAMEGEN'
    $tipoFg = Valor-Opcao 'VICTORY_MENU_FG_TYPE'
    $fg = if ($frames -eq '0') { 'off' } elseif ($tipoFg -eq 'dlss' -or ($tipoFg -eq 'auto' -and $pc.Serie -ge 40)) { 'dlss' } else { 'fsr' }
    $oficial = Pasta-Proj $p
    $destino = $oficial
    if (-not $exp -and (Exp-Instalada)) {
        $r = [Windows.MessageBox]::Show('此目录正在使用实验版构建。编译会切回官方版。继续吗？', 'Victory-CN 启动器', 'YesNo', 'Question')
        if ($r -ne 'Yes') { return }
    }
    # a verificação do darner.exe pronto demora alguns segundos: espera antes de decidir compilar,
    # senão o primeiro uso cai no toolchain inteiro (Git + Rust + Visual Studio, ~5 GB)
    if (-not $exp -and -not $ui.ModoPronto.IsChecked -and -not $script:aplicou.Online -and -not $script:modoTocado) {
        $limite = (Get-Date).AddSeconds(15)
        $anterior = $ui.Status.Text
        $ui.Status.Text = '正在确认是否有现成的 darner.exe…'
        while (-not $script:aplicou.Online -and (Get-Date) -lt $limite) {
            [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background)
            Start-Sleep -Milliseconds 200
        }
        $ui.Status.Text = $anterior
        if ($script:resOnline -and $script:resOnline.Pronto) { $ui.ModoPronto.IsChecked = $true; $script:modoTocado = $false }
    }
    $infoExp = $null
    $infoPronto = $null
    if (-not $exp -and $ui.ModoPronto.IsChecked) {
        $o = $script:resOnline
        if (-not $script:aplicou.Online) { $ui.Erro.Text = '仍在查找可下载的 darner.exe：等“darner.exe”那一行显示版本后再试。'; $ui.Erro.Visibility = 'Visible'; return }
        if (-not ($o -and $o.Pronto)) { $ui.Erro.Text = '未找到可下载的 darner.exe。请检查网络，或选择“在本机编译”。'; $ui.Erro.Visibility = 'Visible'; return }
        $infoPronto = $o.Pronto
    }
    if ($exp) {
        $b = $exp.Info
        $infoExp = @{
            Nome = $b.nome; Base = ([string]$b.base).Substring(0, 7); BaseInteira = [string]$b.base; ExeHash = [string]$b.exe_sha256
            ExeUrl = $(if ($exp.Arquivos['darner.exe']) { $exp.Arquivos['darner.exe'] } else { $exp.Arquivos['victory.exe'] }); Json = ($b | ConvertTo-Json -Depth 4)
        }
        if (-not $infoExp.ExeUrl -or $infoExp.ExeHash.Length -ne 64) { $ui.ExpStatus.Text = '此构建缺少 darner.exe 或 SHA-256。'; return }
        $ui.AbaInst.IsChecked = $true
    }
    $S.Config = @{
        Pasta = $p; Destino = $destino; Jogo = $j; Exp = $infoExp; Oficial = $oficial; Pronto = $infoPronto
        ExeJogo = $(if ($j) { Join-Path $j 'game_scarlett_master.exe' } else { '' })
        Fg = $fg; Dlss = (Valor-Opcao 'VICTORY_MENU_DLSS')
        Opcoes = (Texto-Opcoes (Arq-Opcoes $destino))
        Preload = [bool]$ui.Preload.IsChecked; Serie = $pc.Serie; Build = $pc.BuildReal; Pesos = $pesos; SemWinget = (-not $pc.Winget)
    }
    $S.Done = $false; $S.Ok = $false; $S.Error = $null; $S.Progress = 0; $S.Running = $true
    for ($i = 0; $i -lt 6; $i++) { $S.Steps[$i] = ''; Mostrar-Etapa $i '' }
    if ($infoPronto) { $S.Steps[0] = 'off'; $S.Steps[3] = 'off' } elseif ($infoExp) { $S.Steps[0] = 'off' }
    for ($i = 0; $i -lt 6; $i++) { Mostrar-Etapa $i ([string]$S.Steps[$i]) }
    $ui.Log.Clear()
    foreach ($n in 'Pastas', 'BtnInstalar', 'BtnJogar', 'BtnAbrir', 'Opcoes', 'BtnSalvar', 'BtnPadrao', 'BtnAtuInst', 'ListaExp', 'BtnExpAtualizar', 'BtnExpVoltar') { $ui[$n].IsEnabled = $false }
    $ui.BtnInstalar.Content = '正在安装…'
    $ui.Status.Text = '正在安装，可以保持窗口打开去做别的事。'
    New-Item -ItemType Directory -Force $p | Out-Null
    $script:logArquivo = Join-Path $p ('instalar-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $script:job = [powershell]::Create()
    $script:job.Runspace = $rs
    $S.FnJogar = ${function:Escrever-Jogar}.ToString()   # o worker roda em outro runspace
    $S.Comum = $ComumTxt; $S.UpGit = $UpstreamGit
    [void]$script:job.AddScript($worker.ToString()).AddArgument($S)
    [void]$script:job.BeginInvoke()
    $timer.Start()
}
$ui.BtnInstalar.Add_Click({ Iniciar-Instalacao $null })

$cores = @{ ok = '#57C891'; warn = '#E7B24C'; err = '#EF6B61' }
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(150)
$timer.Add_Tick({
    $item = $null
    $linhas = New-Object System.Text.StringBuilder
    while ($S.Queue.TryDequeue([ref]$item)) {
        $prefixo = switch ($item[0]) { 'ok' { '✓ ' } 'warn' { '! ' } 'err' { '✗ ' } 'out' { '' } default { '· ' } }
        [void]$linhas.AppendLine($prefixo + $item[1])
        if ($item[0] -ne 'out' -and $item[1]) { $ui.Status.Text = $item[1].Trim() }
    }
    if ($linhas.Length -gt 0) {
        $txt = $linhas.ToString()
        $ui.Log.AppendText($txt)
        if ($ui.Log.Text.Length -gt 300000) { $ui.Log.Text = $ui.Log.Text.Substring($ui.Log.Text.Length - 200000) }
        $ui.Log.ScrollToEnd()
        if ($script:logArquivo) { Add-Content -Path $script:logArquivo -Value $txt.TrimEnd() -Encoding UTF8 }
    }
    for ($i = 0; $i -lt 6; $i++) { Mostrar-Etapa $i ([string]$S.Steps[$i]) }
    $ui.Barra.Value = [math]::Min(100, $S.Progress)
    if ($S.Done) {
        $timer.Stop()
        $S.Running = $false
        foreach ($n in 'Pastas', 'BtnInstalar', 'Opcoes', 'BtnSalvar', 'BtnPadrao', 'BtnAtuInst', 'ListaExp', 'BtnExpAtualizar', 'BtnExpVoltar') { $ui[$n].IsEnabled = $true }
        if ($X.Done -and $X.Ok) { Mostrar-Exp }
        $ui.BtnAbrir.IsEnabled = $true
        Varrer-Pasta
        if ($S.Ok) {
            $ui.BtnInstalar.Content = '重新安装'
            $ui.Status.Text = '完成。' + $(if ($S.Config.ExeJogo) { ' 点“开始游戏”。' } else { '' })
            $ui.Status.Foreground = Pincel '#57C891'
            $ui.BtnJogar.IsEnabled = [bool]$S.Config.ExeJogo
        } else {
            $ui.BtnInstalar.Content = '重试'
            $ui.Status.Text = "Falhou: $($S.Error)"
            $ui.Status.Foreground = Pincel '#EF6B61'
        }
    }
})

# ---------------------------------------------------------------------------- aba Builds experimentais
# Pré-releases victory-exp-<commit> do ajcorrea/Victory-NVIDIA: victory.exe já compilado pelo GitHub Actions
# a partir da branch victory-exp (oficial + PRs). Instala em <pasta>\VIctory-NVIDIA-exp, sem Rust nem VS.
$listaExp = {
    param($X)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $cab = @{ 'User-Agent' = 'Victory-CN-Launcher'; 'Accept' = 'application/vnd.github+json' }
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/ajcorrea/Victory-NVIDIA/releases?per_page=30' -Headers $cab -TimeoutSec 15
        $itens = @()
        foreach ($r in @($rel)) {
            if ($r.draft -or $r.tag_name -notlike $X.Prefixo) { continue }
            $arqs = @{}
            foreach ($a in @($r.assets)) { $arqs[$a.name] = $a.browser_download_url }
            if (-not $arqs['build.json']) { continue }
            try {
                # o GitHub entrega o asset como octet-stream: lê como texto e converte
                $w = Invoke-WebRequest -Uri $arqs['build.json'] -Headers @{ 'User-Agent' = 'Victory-CN-Launcher' } -TimeoutSec 30 -UseBasicParsing
                $txt = if ($w.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($w.Content) } else { [string]$w.Content }
                $b = $txt.TrimStart([char]0xFEFF) | ConvertFrom-Json
            } catch { continue }
            $itens += @{ Info = $b; Arquivos = $arqs; Pagina = $r.html_url; Data = ([datetime]$r.published_at).ToLocalTime() }
        }
        # a API do GitHub ordena pela data da tag: aqui, pela de publicação, a mais nova primeiro
        $X.Itens = @($itens | Sort-Object { $_.Data } -Descending | Select-Object -First 5); $X.Ok = $true
    } catch { $X.Ok = $false; $X.Erro = $_.Exception.Message }
    $X.Done = $true
}
$X = [hashtable]::Synchronized(@{ Done = $false })
function Destino-Exp { Destino-Atual }
function Exp-Instalada {
    $m = Join-Path (Destino-Exp) 'build-exp.json'
    if (Test-Path -LiteralPath $m) { try { return (Get-Content -LiteralPath $m -Raw | ConvertFrom-Json) } catch {} }
    return $null
}
function Carregar-Exp {
    $ui.ExpStatus.Text = '正在 GitHub 上查找构建…'
    $ui.ListaExp.Children.Clear()
    $X.Clear(); $X.Done = $false
    $X.Prefixo = if (Eh-Darner (Destino-Atual)) { 'darner-exp-*' } else { 'victory-exp-*' }
    $rs4 = [runspacefactory]::CreateRunspace(); $rs4.Open()
    $j4 = [powershell]::Create(); $j4.Runspace = $rs4
    [void]$j4.AddScript($listaExp.ToString()).AddArgument($X)
    [void]$j4.BeginInvoke()
    $timerExp.Start()
}
function Texto-Exp([string]$t, [string]$cor = '#E9EEF5', [int]$tam = 12, [string]$fonte = $null) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $t; $tb.FontSize = $tam; $tb.Foreground = Pincel $cor; $tb.TextWrapping = 'Wrap'; $tb.VerticalAlignment = 'Center'
    if ($fonte) { $tb.FontFamily = $fonte }
    $tb
}
function Mostrar-Exp {
    $ui.ListaExp.Children.Clear()
    $inst = Exp-Instalada
    if (-not $X.Ok) { $ui.ExpStatus.Text = "无法读取 GitHub 上的构建：$($X.Erro)"; return }
    if (-not $X.Itens -or $X.Itens.Count -eq 0) { $ui.ExpStatus.Text = '还没有发布实验版构建。'; return }
    $ui.ExpStatus.Text = if ($inst) { "Em uso: $($inst.nome). Oficial guardado." } else { '只替换 darner.exe；官方版会保留备份。' }
    $ui.BtnExpVoltar.Visibility = $(if ($inst) { 'Visible' } else { 'Collapsed' })
    $primeira = $true
    foreach ($it in $X.Itens) {
        $b = $it.Info
        $eInst = $inst -and $inst.commit -eq $b.commit
        $card = New-Object Windows.Controls.Border
        $card.CornerRadius = 8; $card.BorderThickness = 1; $card.Padding = '10,8'; $card.Margin = '0,0,0,8'
        $card.BorderBrush = Pincel $(if ($eInst -or ($primeira -and -not $inst)) { '#3ECD8F' } else { '#2F3B4D' })
        $sp = New-Object Windows.Controls.StackPanel
        # linha 1: commit, data, base, selo
        $g1 = New-Object Windows.Controls.DockPanel
        $selo = $null
        if ($eInst) { $selo = @('instalada', '#123524', '#57C891') } elseif ($primeira) { $selo = @('mais nova', '#10382A', '#3ECD8F') }
        if ($selo) {
            $seloB = New-Object Windows.Controls.Border
            $seloB.CornerRadius = 5; $seloB.Padding = '7,1'; $seloB.Background = Pincel $selo[1]
            $seloB.Child = Texto-Exp $selo[0] $selo[2] 11
            [Windows.Controls.DockPanel]::SetDock($seloB, 'Right'); [void]$g1.Children.Add($seloB)
        }
        $l1 = New-Object Windows.Controls.StackPanel; $l1.Orientation = 'Horizontal'
        [void]$l1.Children.Add((Texto-Exp $b.nome '#E9EEF5' 14 'Cascadia Mono, Consolas'))
        $t = Texto-Exp ('  {0:dd/MM/yyyy} · base oficial {1}' -f $it.Data, ([string]$b.base).Substring(0, 7)) '#93A1B5' 11
        [void]$l1.Children.Add($t)
        [void]$g1.Children.Add($l1)
        [void]$sp.Children.Add($g1)
        # linha 2 e 3: PRs e teste
        $prs = (@($b.prs) | ForEach-Object { "#$_" }) -join ' · '
        $l2 = Texto-Exp "PRs  $prs" '#C9D3E0' 12; $l2.Margin = '0,5,0,0'; [void]$sp.Children.Add($l2)
        $teste = if ($b.testada) { $b.testada } else { '暂无' }
        $l3 = Texto-Exp "Testada  $teste" '#C9D3E0' 12; $l3.Margin = '0,2,0,0'; [void]$sp.Children.Add($l3)
        if ($b.observacao) { $l4 = Texto-Exp $b.observacao '#6E7D92' 11; $l4.Margin = '0,2,0,0'; [void]$sp.Children.Add($l4) }
        # botões
        $g2 = New-Object Windows.Controls.DockPanel; $g2.Margin = '0,8,0,0'
        $bt = New-Object Windows.Controls.StackPanel; $bt.Orientation = 'Horizontal'
        [Windows.Controls.DockPanel]::SetDock($bt, 'Right')
        $ver = New-Object Windows.Controls.Button
        $ver.Content = '查看 PR'; $ver.Style = $win.FindResource('Botao'); $ver.Padding = '10,4'; $ver.FontSize = 12; $ver.Margin = '0,0,6,0'
        $ver.Tag = $it.Pagina; $ver.Add_Click({ param($o) Start-Process $o.Tag })
        [void]$bt.Children.Add($ver)
        $ins = New-Object Windows.Controls.Button
        $ins.Content = $(if ($eInst) { 'Reinstalar' } else { '安装此构建' })
        $ins.Style = $win.FindResource($(if ($eInst) { 'Botao' } else { 'Primario' })); $ins.Padding = '12,4'; $ins.FontSize = 12
        $ins.Tag = $it; $ins.IsEnabled = -not $S.Running
        $ins.Add_Click({ param($o) Iniciar-Instalacao $o.Tag })
        [void]$bt.Children.Add($ins)
        [void]$g2.Children.Add($bt)
        $h = ([string]$b.exe_sha256)
        if ($h.Length -ge 8) { [void]$g2.Children.Add((Texto-Exp ('SHA-256 {0}…{1}' -f $h.Substring(0, 4), $h.Substring($h.Length - 4)) '#6E7D92' 11 'Cascadia Mono, Consolas')) }
        [void]$sp.Children.Add($g2)
        $card.Child = $sp
        [void]$ui.ListaExp.Children.Add($card)
        $primeira = $false
    }
}
$timerExp = New-Object Windows.Threading.DispatcherTimer
$timerExp.Interval = [TimeSpan]::FromMilliseconds(300)
$timerExp.Add_Tick({ if ($X.Done) { $timerExp.Stop(); Mostrar-Exp } })
$ui.BtnExpAtualizar.Add_Click({ Carregar-Exp })
$ui.BtnExpVoltar.Add_Click({
    if ($S.Running) { return }
    $d = Destino-Atual
    $exe = Caminho-Exe $d
    $copia = $exe -replace '\.exe$', '-oficial.exe'
    if (-not (Test-Path -LiteralPath $copia)) { $ui.ExpStatus.Text = '未找到官方 exe 的备份：请在“安装”页使用“更新并编译”。'; return }
    try {
        Copy-Item -LiteralPath $copia -Destination $exe -Force
        Remove-Item -LiteralPath (Join-Path $d 'build-exp.json') -Force
        $ui.Status.Text = '已恢复官方版。'; $ui.Status.Foreground = Pincel '#57C891'
        Mostrar-Exp; Varrer-Pasta
    } catch { $ui.ExpStatus.Text = "恢复失败：$($_.Exception.Message)（游戏是否还开着？）" }
})

# ---------------------------------------------------------------------------- verificar arquivos do jogo (integridade)
# Referência: instalador/integridade.json do repositório (SHA-256 de um dump que funciona), por versão do jogo.
# Básica = "basico"; completa = "basico" + "demais". Só lê os arquivos.
$UrlIntegridade = 'https://raw.githubusercontent.com/ajcorrea/Victory-NVIDIA/main/instalador/integridade.json'
function Escrever-Log([string]$t, [string]$tipo = 'info') {
    $prefixo = switch ($tipo) { 'ok' { '✓ ' } 'warn' { '! ' } 'fail' { '✗ ' } 'out' { '  ' } default { '· ' } }
    $ui.Log.AppendText($prefixo + $t + "`r`n"); $ui.Log.ScrollToEnd()
}
$V = [hashtable]::Synchronized(@{ Done = $true; Cancelar = $false; Fila = [Collections.Queue]::Synchronized((New-Object Collections.Queue)) })
$verifica = {
    param($V, [string]$raiz, $itens, [string]$modo)
    function Diz([string]$t, [string]$tipo = 'info') { $V.Fila.Enqueue(@($t, $tipo)) }
    try {
        $ini = Get-Date
        $total = 0; foreach ($i in $itens) { $total += [int64]$i.bytes }
        # 1) tamanhos de todos, na hora
        $paraHash = New-Object Collections.Generic.List[object]
        $faltam = 0; $tamanho = 0
        foreach ($i in $itens) {
            $p = Join-Path $raiz $i.nome
            if (-not [IO.File]::Exists($p)) { Diz "FALTA      $($i.nome)" 'fail'; $faltam++; continue }
            $len = (New-Object IO.FileInfo $p).Length
            if ($len -ne [int64]$i.bytes) { Diz ("TAMANHO    {0}  (tem {1:N0}, esperado {2:N0} bytes)" -f $i.nome, $len, [int64]$i.bytes) 'fail'; $tamanho++; continue }
            $paraHash.Add($i)
        }
        Diz ("Tamanhos conferidos: {0} de {1} arquivos batem; calculando o SHA-256 deles..." -f $paraHash.Count, $itens.Count)
        # 2) SHA-256 (CNG: usa as instruções SHA da CPU), com progresso e cancelamento dentro do arquivo
        $alvo = 0; foreach ($i in $paraHash) { $alvo += [int64]$i.bytes }
        $lido = 0; $ok = 0; $diferente = 0
        $buf = New-Object byte[] (4MB)
        foreach ($i in $paraHash) {
            if ($V.Cancelar) { break }
            $V.Arquivo = $i.nome
            try { $sha = New-Object Security.Cryptography.SHA256Cng } catch { $sha = [Security.Cryptography.SHA256]::Create() }
            $fs = New-Object IO.FileStream((Join-Path $raiz $i.nome), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read, 1MB, [IO.FileOptions]::SequentialScan)
            try {
                while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
                    [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
                    $lido += $n
                    $V.Pct = if ($alvo) { 100.0 * $lido / $alvo } else { 100 }
                    $seg = ((Get-Date) - $ini).TotalSeconds
                    $V.Vel = if ($seg -gt 0.5) { $lido / 1MB / $seg } else { 0 }
                    if ($V.Cancelar) { break }
                }
                if ($V.Cancelar) { break }
                [void]$sha.TransformFinalBlock($buf, 0, 0)
                $h = ([BitConverter]::ToString($sha.Hash)).Replace('-', '')
            } finally { $fs.Dispose(); $sha.Dispose() }
            if ($h -eq ([string]$i.sha256).ToUpper()) { $ok++; Diz "OK         $($i.nome)" 'out' }
            else { $diferente++; Diz "不一致  $($i.nome)  （内容与参考不符）" 'fail' }
        }
        $min = ((Get-Date) - $ini).TotalMinutes
        $V.Resumo = '{0}: {1} ok, {2} missing, {3} wrong size, {4} content mismatch ({5:N1} min)' -f $modo, $ok, $faltam, $tamanho, $diferente, $min
        $V.Problemas = $faltam + $tamanho + $diferente
        if ($V.Cancelar) { Diz "校验已取消。$($V.Resumo)" 'warn' }
        elseif ($V.Problemas) {
            Diz $V.Resumo 'fail'
            Diz 'Some files differ from the reference dump: download or copy the ones listed above again.' 'warn'
        } else { Diz $V.Resumo 'ok'; Diz '所有文件与参考转储一致。' 'ok' }
    } catch { Diz "校验失败：$($_.Exception.Message)" 'fail' }
    $V.Done = $true
}
function Versao-Jogo([string]$raiz) {
    $m = Join-Path $raiz 'appxmanifest.xml'
    if (-not (Test-Path -LiteralPath $m)) { return $null }
    try { ([xml](Get-Content -LiteralPath $m -Raw)).Package.Identity.Version } catch { $null }
}
# janela de escolha: básica ou completa
function Escolher-Verificacao([string]$ver, $ref) {
    $nb = @($ref.basico.PSObject.Properties).Count
    $gb = [double]$ref.resumo.bytes / 1GB
    [xml]$x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="校验游戏文件" SizeToContent="WidthAndHeight" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        Background="#222C3B" Foreground="#E9EEF5" FontFamily="Segoe UI" FontSize="12">
  <StackPanel Margin="18,16" Width="380">
    <TextBlock Text="校验游戏文件" FontSize="15" FontWeight="SemiBold"/>
    <TextBlock Text="版本 $ver · 参考数据更新于 $($script:refIntegridade.atualizado)" Foreground="#93A1B5" Margin="0,2,0,12"/>
    <RadioButton x:Name="OpBasica" GroupName="m" IsChecked="True" Foreground="#E9EEF5" Margin="0,0,0,8">
      <StackPanel>
        <TextBlock><Run Text="基础" FontWeight="SemiBold"/><Run Text=" · $nb arquivos principais, cerca de 1 min"/></TextBlock>
        <TextBlock Text="exe、着色器和小包。能发现大多数问题。" Foreground="#93A1B5" FontSize="11"/>
      </StackPanel>
    </RadioButton>
    <RadioButton x:Name="OpCompleta" GroupName="m" Foreground="#E9EEF5">
      <StackPanel>
        <TextBlock><Run Text="完整" FontWeight="SemiBold"/><Run Text=" · $($ref.resumo.arquivos) arquivos, $('{0:N0}' -f $gb) GB"/></TextBlock>
        <TextBlock Text="耗时从几分钟（固态硬盘）到一小时以上（机械硬盘）。" Foreground="#3ECD8F" FontSize="11"/>
      </StackPanel>
    </RadioButton>
    <TextBlock Text="只读取文件，会先核对所有文件的大小。" Foreground="#6E7D92" FontSize="11" Margin="0,10,0,12"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
      <Button x:Name="Cancela" Content="取消" Padding="12,4" Margin="0,0,6,0" IsCancel="True"/>
      <Button x:Name="Ok" Content="开始校验" Padding="14,4" IsDefault="True" Background="#3ECD8F" Foreground="#06251A" BorderThickness="0"/>
    </StackPanel>
  </StackPanel>
</Window>
"@
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $w.Owner = $win
    $w.FindName('Ok').Add_Click({ $w.DialogResult = $true })
    if (-not $w.ShowDialog()) { return $null }
    if ($w.FindName('OpCompleta').IsChecked) { 'completa' } else { 'basica' }
}
$timerVer = New-Object Windows.Threading.DispatcherTimer
$timerVer.Interval = [TimeSpan]::FromMilliseconds(250)
$timerVer.Add_Tick({
    while ($V.Fila.Count -gt 0) { $l = $V.Fila.Dequeue(); Escrever-Log $l[0] $l[1] }
    $ui.Barra.Value = [math]::Min(100, [double]$V.Pct)
    if ($V.Arquivo) { $ui.Status.Text = ('Verificando {0} ({1:N0} MB/s)...' -f $V.Arquivo, [double]$V.Vel); $ui.Status.Foreground = Pincel '#93A1B5' }
    if ($V.Done) {
        $timerVer.Stop()
        $S.Running = $false
        foreach ($n in 'TxtPasta', 'BtnPasta', 'TxtJogo', 'BtnJogo', 'Preload', 'BtnInstalar', 'Opcoes', 'BtnSalvar', 'BtnPadrao', 'BtnAtuInst', 'ListaExp', 'BtnExpAtualizar', 'BtnExpVoltar', 'BtnJogar', 'BtnAbrir') { $ui[$n].IsEnabled = $true }
        $ui.BtnVerificar.Content = '校验文件'
        $ui.Status.Text = if ($V.Resumo) { $V.Resumo } else { '校验完成。' }
        $ui.Status.Foreground = Pincel $(if ($V.Problemas) { '#EF6B61' } else { '#57C891' })
        $ui.BtnVerificar.ToolTip = "最近检测：$($ui.Status.Text)"
        Varrer-Pasta
    }
})
$ui.BtnVerificar.Add_Click({
    if (-not $V.Done) { $V.Cancelar = $true; $ui.BtnVerificar.Content = '正在取消…'; return }
    if ($S.Running) { return }
    $raiz = $ui.TxtJogo.Text.Trim().Trim('"').TrimEnd('\')
    if (-not $raiz -or -not (Test-Path -LiteralPath (Join-Path $raiz 'game_scarlett_master.exe'))) {
        $ui.Status.Text = '请先选择游戏目录（含 game_scarlett_master.exe）。'; $ui.Status.Foreground = Pincel '#EF6B61'; return
    }
    $ver = Versao-Jogo $raiz
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $local = Join-Path $AppDir 'integridade.json'   # uma referência ao lado do instalador tem prioridade (teste, sem internet)
        if (Test-Path -LiteralPath $local) { $txt = [IO.File]::ReadAllText($local) }
        else {
            $w = Invoke-WebRequest -Uri "$UrlIntegridade`?t=$([DateTime]::UtcNow.Ticks)" -UseBasicParsing -TimeoutSec 15
            $txt = if ($w.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($w.Content) } else { [string]$w.Content }
        }
        $script:refIntegridade = $txt.TrimStart([char]0xFEFF) | ConvertFrom-Json
    } catch { $ui.Status.Text = "下载参考数据失败：$($_.Exception.Message)"; $ui.Status.Foreground = Pincel '#EF6B61'; return }
    $ref = if ($ver) { $script:refIntegridade.versoes.$ver } else { $null }
    if (-not $ref) {
        $tem = (@($script:refIntegridade.versoes.PSObject.Properties) | ForEach-Object Name) -join ', '
        [void][Windows.MessageBox]::Show("No reference yet for version $(if ($ver) { $ver } else { 'this game' }).`nVersions with a reference: $tem.", 'Victory-CN 启动器', 'OK', 'Information')
        return
    }
    $modo = Escolher-Verificacao $ver $ref
    if (-not $modo) { return }
    $itens = New-Object Collections.Generic.List[object]
    $listas = if ($modo -eq 'completa') { @($ref.basico, $ref.demais) } else { @($ref.basico) }
    foreach ($lista in $listas) { foreach ($p in $lista.PSObject.Properties) { $itens.Add([pscustomobject]@{ nome = $p.Name; bytes = [int64]$p.Value.bytes; sha256 = $p.Value.sha256 }) } }
    $rotulo = if ($modo -eq 'completa') { '完整校验' } else { '基础校验' }
    Escrever-Log "game files list (version $ver, $($itens.Count) files) at $raiz" 'info'
    $S.Running = $true
    foreach ($n in 'TxtPasta', 'BtnPasta', 'TxtJogo', 'BtnJogo', 'Preload', 'BtnInstalar', 'Opcoes', 'BtnSalvar', 'BtnPadrao', 'BtnAtuInst', 'ListaExp', 'BtnExpAtualizar', 'BtnExpVoltar', 'BtnJogar', 'BtnAbrir') { $ui[$n].IsEnabled = $false }
    $ui.BtnVerificar.Content = '取消校验'
    $ui.Barra.Value = 0
    $V.Done = $false; $V.Cancelar = $false; $V.Pct = 0; $V.Vel = 0; $V.Arquivo = $null; $V.Resumo = $null; $V.Problemas = 0; $V.Fila.Clear()
    $rs5 = [runspacefactory]::CreateRunspace(); $rs5.Open()
    $j5 = [powershell]::Create(); $j5.Runspace = $rs5
    [void]$j5.AddScript($verifica.ToString()).AddArgument($V).AddArgument($raiz).AddArgument($itens.ToArray()).AddArgument($rotulo)
    [void]$j5.BeginInvoke()
    $timerVer.Start()
})

# ---------------------------------------------------------------------------- logs do jogo (VIctory)
$PastaLogsJogo = Join-Path (Pasta-Dados) 'logs'
function Ultimo-LogJogo {
    if (-not (Test-Path -LiteralPath $PastaLogsJogo)) { return $null }
    Get-ChildItem -LiteralPath $PastaLogsJogo -Filter '*-nvidia-*.log' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
# resumo de um log do VIctory: duração, tempo de quadro, travadas, memória, avisos e erros
function Resumo-LogJogo($arq) {
    $esc = [char]27
    $ini = $null; $fim = $null; $cabecalho = $null
    $med = New-Object Collections.Generic.List[double]
    $quadros = 0; $acima100 = 0; $pressao = 0; $semEspaco = 0
    $avisos = @{}; $erros = @{}
    foreach ($l in [IO.File]::ReadLines($arq.FullName)) {
        if ($l.IndexOf($esc) -ge 0) { $l = $l -replace '\x1b\[[0-9;]*m', '' }
        if (-not $cabecalho -and $l.StartsWith('# console=')) { $cabecalho = $l.Substring(0, [math]::Min(220, $l.Length)) }
        if ($l.Length -gt 27 -and $l[4] -eq '-' -and $l[10] -eq 'T') {
            $ts = $l.Substring(0, 19); if (-not $ini) { $ini = $ts }; $fim = $ts
        }
        if ($l -match 'frame times: (\d+) frames, median ([\d.]+) ms.*; (\d+) over 50 ms, (\d+) over 100') {
            $m = [double]::Parse($Matches[2], [Globalization.CultureInfo]::InvariantCulture)
            if ($m -gt 10) { $med.Add($m); $quadros += [int]$Matches[1]; $acima100 += [int]$Matches[4] }
        } elseif ($l -match '\s(WARN|ERROR)\s+(\S+?):?\s+(.*)$') {
            $chave = ($Matches[2] + ': ' + ($Matches[3] -replace '\d+', 'N')); $chave = $chave.Substring(0, [math]::Min(130, $chave.Length))
            $alvo = if ($Matches[1] -eq 'ERROR') { $erros } else { $avisos }
            $alvo[$chave] = 1 + [int]$alvo[$chave]
            if ($l -match 'host memory pressure') { $pressao++ }
            if ($l -match 'no room for more') { $semEspaco++ }
        }
    }
    $s = New-Object Collections.Generic.List[string]
    $s.Add("Game log: $($arq.Name)  ($([math]::Round($arq.Length / 1MB, 1)) MB)")
    if ($ini) { $s.Add("Session: $ini -> $fim (UTC)") }
    if ($cabecalho) { $s.Add($cabecalho) }
    if ($med.Count) {
        $o = $med.ToArray(); [Array]::Sort($o)
        $s.Add(('Tempo de quadro: mediana {0:N1} ms (p25 {1:N1}, p75 {2:N1}), {3} quadros, {4:N2}% acima de 100 ms' -f $o[[int]($o.Length / 2)], $o[[int]($o.Length / 4)], $o[[int](3 * $o.Length / 4)], $quadros, (100.0 * $acima100 / [math]::Max(1, $quadros))))
    }
    if ($pressao) { $s.Add("Host memory pressure: $pressao time(s)") }
    if ($semEspaco) { $s.Add("VRAM cheia (texturas esperando): $semEspaco vez(es)") }
    foreach ($par in @(@('Erros', $erros), @('Avisos', $avisos))) {
        $h = $par[1]
        if ($h.Count) {
            $s.Add("$($par[0]) ($(($h.Values | Measure-Object -Sum).Sum)):")
            $h.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 8 | ForEach-Object { $s.Add(('  {0,5}  {1}' -f $_.Value, $_.Key)) }
        }
    }
    $s -join "`r`n"
}
$ui.BtnLogsJogo.Add_Click({
    if (Test-Path -LiteralPath $PastaLogsJogo) { Start-Process explorer.exe $PastaLogsJogo }
    else { $ui.Status.Text = '游戏还没有生成任何日志。'; $ui.Status.Foreground = Pincel '#93A1B5' }
})
function Atualizar-DicaLogs {
    $u = Ultimo-LogJogo
    $ui.BtnLogsJogo.ToolTip = if ($u) { "Latest: $($u.Name) ($($u.LastWriteTime.ToString('dd/MM HH:mm')), $([math]::Round($u.Length / 1MB, 1)) MB)" } else { '游戏还没有生成任何日志。' }
}

# salva o log da tela, com um cabeçalho do PC e da versão e o resumo do último log do jogo
$ui.BtnSalvarLog.Add_Click({
    $ultimo = Ultimo-LogJogo
    if (-not $ui.Log.Text.Trim() -and -not $ultimo) { $ui.Status.Text = '暂无可保存的日志。'; $ui.Status.Foreground = Pincel '#93A1B5'; return }
    $d = New-Object Microsoft.Win32.SaveFileDialog
    $d.Title = '保存日志'
    $d.Filter = 'Log (*.log)|*.log|Texto (*.txt)|*.txt'
    $d.FileName = 'instalador-victory-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date)
    $pIni = $ui.TxtPasta.Text.Trim().Trim('"')
    if ($pIni -and (Test-Path -LiteralPath $pIni)) { $d.InitialDirectory = $pIni }
    if (-not $d.ShowDialog($win)) { return }
    $cab = @(
        "Victory-CN launcher v$AppVersao ($AppBuild, $Modo) - $(Get-Date -Format 'dd/MM/yyyy HH:mm')",
        "PC: $($pc.Gpu) $($pc.VramGB) GB | $($pc.Cpu) | $($pc.RamGB) GB | $($pc.Windows)",
        "路径：$($ui.TxtPasta.Text) | 游戏：$($ui.TxtJogo.Text)",
        ('-' * 80), ''
    ) -join "`r`n"
    if ($ultimo) {
        $ui.Status.Text = '正在读取游戏日志…'; $ui.Status.Foreground = Pincel '#93A1B5'
        $win.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
        try { $cab += (Resumo-LogJogo $ultimo) + "`r`n" + ('-' * 80) + "`r`n`r`n" } catch { $cab += "Game log: could not read $($ultimo.Name) ($($_.Exception.Message))`r`n`r`n" }
    }
    try {
        [IO.File]::WriteAllText($d.FileName, $cab + ($ui.Log.Text -replace "(?<!`r)`n", "`r`n"), (New-Object Text.UTF8Encoding $true))
        $ui.Status.Text = "Log salvo em $($d.FileName)"; $ui.Status.Foreground = Pincel '#57C891'
    } catch {
        $ui.Status.Text = "保存日志失败：$($_.Exception.Message)"; $ui.Status.Foreground = Pincel '#EF6B61'
    }
})

$ui.BtnAbrir.Add_Click({
    $d = if ($S.Config -and $S.Config.Destino) { $S.Config.Destino } else { Destino-Atual }
    if (Test-Path -LiteralPath $d) { Start-Process explorer.exe $d } else { Start-Process explorer.exe (Split-Path $d) }
})
$ui.BtnJogar.Add_Click({
    $d = if ($S.Config -and $S.Config.Destino) { $S.Config.Destino } else { Destino-Atual }
    $cmd = Join-Path $d 'jogar.cmd'
    [void](Reparar-Jogar $d)
    try { [void](Limpar-Padroes $d) } catch {}
    if (Test-Path -LiteralPath $cmd) {
        Start-Process $cmd -WorkingDirectory $d
        $ui.Status.Text = '游戏已启动。日志位于 %LOCALAPPDATA%\darner\logs。'; $ui.Status.Foreground = Pincel '#93A1B5'
    } else { $ui.Status.Text = '未找到 jogar.cmd：请点击“安装”。'; $ui.Status.Foreground = Pincel '#EF6B61' }
})

# ---------------------------------------------------------------------------- atualização do próprio instalador
$modoTxt = @{ exe = 'exe'; ps1 = 'script (.ps1)'; irm = 'remoto (irm)' }[$Modo]
# 13 dá azar: na tela aparece 12+1 (a versão de verdade não muda)
function Versao-Tela([string]$v) { $v -replace '(^|\.)13$', '${1}12+1' }
$ui.InstVer.Text = 'Victory-CN v{0} · {1}' -f (Versao-Tela $AppVersao), $(if ($AppBuild -eq 'dev') { 'dev' } else { "build $AppBuild" })
$ui.InstVer.ToolTip = "Rodando como $modoTxt."

# consulta as releases do instalador (tags instalador-v*) e acha a mais nova
$verificaInst = {
    param($U, [string]$atual)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $cab = @{ 'User-Agent' = 'Victory-CN-Launcher'; 'Accept' = 'application/vnd.github+json' }
        $lista = Invoke-RestMethod -Uri 'https://api.github.com/repos/ajcorrea/Victory-NVIDIA/releases?per_page=30' -Headers $cab -TimeoutSec 10
        $melhor = $null; $vm = [version]'0.0.0'
        foreach ($r in @($lista)) {
            if ($r.draft -or $r.prerelease -or $r.tag_name -notmatch '^instalador-v(\d+\.\d+\.\d+)$') { continue }
            $v = [version]$Matches[1]
            if ($v -gt $vm) { $vm = $v; $melhor = $r }
        }
        if ($melhor) {
            $arqs = @{}
            foreach ($a in @($melhor.assets)) { $arqs[$a.name] = $a.browser_download_url }
            $U.Arquivos = $arqs; $U.Ultima = $vm.ToString(); $U.Pagina = $melhor.html_url
            $U.Nova = $vm -gt [version]$atual
        }
        $U.Verificou = $true
    } catch { $U.Verificou = $false }
    $U.Done = $true
}

# baixa o exe ou o .ps1 novo e confere com o SHA256SUMS.txt da mesma release
$baixaInst = {
    param($U, [string]$nome, [string]$url, [string]$urlSomas)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        $dir = Join-Path $env:TEMP 'Instalador-VIctory-atualizacao'
        New-Item -ItemType Directory -Force $dir | Out-Null
        $arq = Join-Path $dir $nome
        $somas = Join-Path $dir 'SHA256SUMS.txt'
        Invoke-WebRequest -Uri $url -OutFile $arq -UseBasicParsing -TimeoutSec 180
        Invoke-WebRequest -Uri $urlSomas -OutFile $somas -UseBasicParsing -TimeoutSec 30
        $esperado = $null
        foreach ($l in Get-Content $somas) {
            if ($l -match '^([0-9A-Fa-f]{64})\s+(\S+)$' -and $Matches[2] -eq $nome) { $esperado = $Matches[1].ToUpper() }
        }
        if (-not $esperado) { throw "release SHA256SUMS.txt does not list $nome" }
        $h = (Get-FileHash $arq -Algorithm SHA256).Hash
        if ($h -ne $esperado) { throw "SHA-256 of $nome does not match the release" }
        if ($nome -like '*.exe') {
            $sig = Get-AuthenticodeSignature $arq
            if ($sig.Status -notin 'Valid', 'NotSigned') { throw "invalid digital signature ($($sig.Status))" }
        }
        $U.Baixado = $arq; $U.Ok = $true
    } catch { $U.Erro = $_.Exception.Message; $U.Ok = $false }
    $U.Done = $true
}

$U = [hashtable]::Synchronized(@{ Done = $false })
$abrirPagina = $false
function Rodar-Inst([scriptblock]$bloco, [object[]]$argumentos) {
    $rs3 = [runspacefactory]::CreateRunspace(); $rs3.Open()
    $j3 = [powershell]::Create(); $j3.Runspace = $rs3
    [void]$j3.AddScript($bloco.ToString())
    foreach ($a in $argumentos) { [void]$j3.AddArgument($a) }
    [void]$j3.BeginInvoke()
    $timerInst.Start()
}
function Verificar-Instalador {
    return   # versao zh: auto-atualizacao desativada de proposito (evita sobrescrever este script)   # cópia do repositório: não se atualiza sozinha
    $U.Clear(); $U.Done = $false; $U.Fase = 'verificar'
    Rodar-Inst $verificaInst @($U, $AppVersao)
}
function Falha-Inst([string]$msg) {
    $ui.FaixaTxt.Text = "更新失败：$msg ｜ 请到发布页下载 v$(Versao-Tela $U.Ultima)。"
    $ui.BtnAtuInst.Content = '打开发布页'; $script:abrirPagina = $true
    $ui.BtnAtuInst.IsEnabled = $true; $ui.BtnAtuDepois.IsEnabled = $true
}
# troca o arquivo e reabre o instalador com as mesmas pastas
function Trocar-Instalador([string]$novo) {
    $argsNovo = @('-Pasta', "`"$($ui.TxtPasta.Text.Trim().Trim('"'))`"")
    $jg = $ui.TxtJogo.Text.Trim().Trim('"')
    if ($jg) { $argsNovo += @('-Jogo', "`"$jg`"") }
    try {
        if ($Modo -eq 'exe') {
            # o Windows deixa renomear um exe aberto: o atual vira .old (apagado na próxima abertura)
            $velho = "$ExeAtual.old"
            if (Test-Path -LiteralPath $velho) { Remove-Item -LiteralPath $velho -Force }
            [IO.File]::Move($ExeAtual, $velho)
            try { Copy-Item -LiteralPath $novo -Destination $ExeAtual -Force }
            catch { [IO.File]::Move($velho, $ExeAtual); throw }
            Start-Process -FilePath $ExeAtual -ArgumentList $argsNovo -WorkingDirectory (Split-Path $ExeAtual)
        } else {
            Copy-Item -LiteralPath $novo -Destination $ScriptAtual -Force
            $a = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptAtual`"") + $argsNovo
            if ($Modo -eq 'irm') { $a += '-ViaWeb' }
            Start-Process powershell.exe -ArgumentList $a
        }
        $win.Close()
    } catch {
        $m = $_.Exception.Message
        if ($_.Exception -is [UnauthorizedAccessException]) { $m = 'no permission to replace the file in this folder.' }
        Falha-Inst $m
    }
}

$timerInst = New-Object Windows.Threading.DispatcherTimer
$timerInst.Interval = [TimeSpan]::FromMilliseconds(300)
$timerInst.Add_Tick({
    if (-not $U.Done) { return }
    $timerInst.Stop()
    if ($U.Fase -eq 'verificar') {
        if (-not $U.Verificou) { $ui.InstVer.ToolTip = "当前运行方式 $modoTxt。无法检查是否有新版本。"; return }
        if ($U.Nova -and $U.Ultima -ne $script:avisoDispensado) {
            $ui.FaixaTxt.Text = if ($Modo -eq 'irm') {
                "你正在运行旧版安装器（v$(Versao-Tela $AppVersao)），最新为 v$(Versao-Tela $U.Ultima)。"
            } else { "安装器有新版本：v$(Versao-Tela $U.Ultima)，你当前是 v$(Versao-Tela $AppVersao)。" }
            $ui.BtnAtuInst.IsEnabled = -not $S.Running
            $ui.FaixaInst.Visibility = 'Visible'
        } else {
            $ui.InstVer.ToolTip = "当前运行方式 $modoTxt。已是最新版本。"
        }
    } elseif ($U.Ok) {
        Trocar-Instalador $U.Baixado
    } else {
        Falha-Inst "$($U.Erro)."
    }
})

$ui.BtnAtuInst.Add_Click({
    if ($S.Running) { return }
    if ($script:abrirPagina -or -not $U.Arquivos) { if ($U.Pagina) { Start-Process $U.Pagina } else { Start-Process "$GitHub/releases" }; return }
    $nome = if ($Modo -eq 'exe') { 'Instalador-VIctory.exe' } else { 'instalar-victory.ps1' }
    $url = $U.Arquivos[$nome]; $urlS = $U.Arquivos['SHA256SUMS.txt']
    if (-not $url -or -not $urlS) { Falha-Inst "the release does not contain $nome."; return }
    $ui.BtnAtuInst.IsEnabled = $false; $ui.BtnAtuDepois.IsEnabled = $false
    $ui.BtnAtuInst.Content = '正在下载…'
    $U.Done = $false; $U.Fase = 'baixar'; $U.Ok = $false; $U.Erro = $null
    Rodar-Inst $baixaInst @($U, $nome, $url, $urlS)
})
$ui.BtnAtuDepois.Add_Click({ $ui.FaixaInst.Visibility = 'Collapsed'; $script:avisoDispensado = $U.Ultima })

# ---------------------------------------------------------------------------- atualização automática da tela
# A cada 5 min relê a pasta (shaders, pipelines, exe) sem apagar a tela; a cada 15 min também o GitHub
# (commits novos, exe pronto) e se há instalador novo. Ao fechar o jogo, relê na hora. Nada roda
# enquanto instala ou com o jogo aberto (o "warm --limit 0" usaria o victory.exe junto com o jogo).
$script:jogoAberto = $false; $script:voltasAuto = 0
function Jogo-Aberto { [bool](Get-Process -Name 'victory', 'darner' -ErrorAction SilentlyContinue) }
$ui.BtnRefresh.Add_MouseLeftButtonUp({
    if ($S.Running) { return }
    if (Jogo-Aberto) { $ui.Status.Text = '请关闭游戏后再刷新数据。'; $ui.Status.Foreground = Pincel '#93A1B5'; return }
    $R.CacheAssin = $null   # o ↻ lê tudo de novo
    Varrer-Pasta -Silencioso
    if (-not $timerInst.IsEnabled) { Verificar-Instalador }
})
$ui.BtnRefresh.Add_MouseEnter({ $ui.BtnRefresh.Foreground = Pincel '#3ECD8F' })
$ui.BtnRefresh.Add_MouseLeave({ $ui.BtnRefresh.Foreground = Pincel '#6E7D92' })
$timerAuto = New-Object Windows.Threading.DispatcherTimer
$timerAuto.Interval = [TimeSpan]::FromSeconds(5)
$script:proximaAuto = (Get-Date).AddMinutes(5)
$timerAuto.Add_Tick({
    $aberto = Jogo-Aberto
    if ($script:jogoAberto -and -not $aberto -and -not $S.Running) {
        # o jogo acabou de fechar: pipelines e log mudaram
        $script:jogoAberto = $false
        Varrer-Pasta -Silencioso -SemOnline
        $script:proximaAuto = (Get-Date).AddMinutes(5)
        return
    }
    $script:jogoAberto = $aberto
    if ($aberto -or $S.Running -or $timerInst.IsEnabled -or (Get-Date) -lt $script:proximaAuto) { return }
    $script:proximaAuto = (Get-Date).AddMinutes(5)
    $script:voltasAuto++
    $online = ($script:voltasAuto % 3) -eq 0
    if ($online) { Varrer-Pasta -Silencioso; Verificar-Instalador } else { Varrer-Pasta -Silencioso -SemOnline }
})
$timerAuto.Start()

$win.Add_Closing({
    param($sender, $e)
    if ($S.Running) {
        $resp = [Windows.MessageBox]::Show('安装仍在进行，确定停止并关闭吗？', 'Victory-CN 启动器', 'YesNo', 'Warning')
        if ($resp -ne 'Yes') { $e.Cancel = $true; return }
        try { if ($S.Proc -and -not $S.Proc.HasExited) { $S.Proc.Kill() } } catch {}
        try { $script:job.Stop() } catch {}
    }
    Salvar-Estado
    Parar-Ping
})

# barra de título escura (Windows 11) e console escondido
$win.Add_SourceInitialized({
    try {
        $h = (New-Object Windows.Interop.WindowInteropHelper $win).Handle
        $um = 1
        [void][VicUi.Native]::DwmSetWindowAttribute($h, 20, [ref]$um, 4)
    } catch {}
})
try { [void][VicUi.Native]::ShowWindow([VicUi.Native]::GetConsoleWindow(), 0) } catch {}

$win.Add_ContentRendered({
    Registrar-Inicio ('窗口已显示 · 版本 ' + $AppVersao)
    try { if (Reparar-Jogar (Destino-Atual)) { Log 'jogar.cmd shortcut adjusted to scripts\play-nvidia.ps1 (VIctory v2026.11.30.03 or newer)' 'ok' } } catch {}
    try { $np = Limpar-Padroes (Destino-Atual); if ($np -gt 0) { Log "darner-settings.txt: removed $np lines the 1.1.4 wrote (the Darner now hands the defaults to the script)" 'ok' } } catch {}
    Varrer-Pasta; Varrer-Jogo; Verificar-Instalador
    Iniciar-Ping
    # sobra da troca do exe (a versão anterior, renomeada para .old)
    if ($Modo -eq 'exe') { try { Remove-Item -LiteralPath "$ExeAtual.old" -Force -ErrorAction Stop } catch {} }
})
try {
    $wa = [Windows.SystemParameters]::WorkArea
    $win.MaxHeight = [Math]::Max(520, $wa.Height - 24)
    $win.MaxWidth  = [Math]::Max(880, $wa.Width - 24)
    if ($win.Height -gt $win.MaxHeight) { $win.Height = $win.MaxHeight }
} catch {}
$win.ShowDialog()
