# ScreenTime - Full Auto Installer
# Right-click -> Run with PowerShell  OR  double-click BUILD.bat

$ErrorActionPreference = "Stop"
$ROOT = $PSScriptRoot
$PROJ = Join-Path $ROOT "ScreenTime"
$DIST = Join-Path $ROOT "dist"

# ── Find or download dotnet ───────────────────────────────────────────────────
$dotnet = "$env:USERPROFILE\.dotnet\dotnet.exe"
if (-not (Test-Path $dotnet)) { $dotnet = "C:\Program Files\dotnet\dotnet.exe" }
if (-not (Test-Path $dotnet)) {
    $sys = Get-Command dotnet -ErrorAction SilentlyContinue
    if ($sys) { $dotnet = $sys.Source }
}
if (-not (Test-Path $dotnet)) {
    Write-Host "  Downloading .NET 8 SDK..." -ForegroundColor Yellow
    $ins = "$env:TEMP\dotnet-install.ps1"
    Invoke-WebRequest "https://dot.net/v1/dotnet-install.ps1" -OutFile $ins
    & $ins -Channel 8.0 -InstallDir "$env:USERPROFILE\.dotnet"
    $dotnet = "$env:USERPROFILE\.dotnet\dotnet.exe"
}
Write-Host "  Using: $dotnet" -ForegroundColor Gray

Write-Host "  [1/3] Preparing folders..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $PROJ | Out-Null
New-Item -ItemType Directory -Force -Path "$PROJ\ScreenTime" | Out-Null
New-Item -ItemType Directory -Force -Path $DIST  | Out-Null
$PROJ = Join-Path $PROJ "ScreenTime"

# ── README ───────────────────────────────────────────────────────────────────
@'
Screen Time - Parental Control App
===================================

Default PIN: 0000

Change this PIN after first login via the Settings tab.
'@ | Set-Content (Join-Path $ROOT "README.txt") -Encoding UTF8

Write-Host "  [2/3] Writing source files..." -ForegroundColor Cyan

# ── ScreenTime.csproj ─────────────────────────────────────────────────────────
@'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>WinExe</OutputType>
    <TargetFramework>net8.0-windows</TargetFramework>
    <UseWPF>true</UseWPF>
    <Nullable>enable</Nullable>
    <RuntimeIdentifier>win-x64</RuntimeIdentifier>
    <SelfContained>true</SelfContained>
    <PublishSingleFile>true</PublishSingleFile>
    <IncludeNativeLibrariesForSelfExtract>true</IncludeNativeLibrariesForSelfExtract>
    <ApplicationIcon Condition="Exists('icon.ico')">icon.ico</ApplicationIcon>
  </PropertyGroup>
  <PropertyGroup>
    <UseWindowsForms>true</UseWindowsForms>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.Win32.Registry" Version="5.0.0"/>
    <Resource Include="icon.ico" Condition="Exists('icon.ico')" />
  </ItemGroup>
</Project>
'@ | Set-Content "$PROJ\ScreenTime.csproj" -Encoding UTF8
@'
<Application x:Class="ScreenTime.App"
             xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
             xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"/>
'@ | Set-Content "$PROJ\App.xaml" -Encoding UTF8

# ── App.xaml.cs ───────────────────────────────────────────────────────────────
@'
using System;
using System.Windows;
namespace ScreenTime;
public partial class App : Application {
    protected override void OnStartup(StartupEventArgs e) {
        var crash = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "screentime_crash.txt");
        AppDomain.CurrentDomain.UnhandledException += (s, ex) =>
            System.IO.File.WriteAllText(crash, ex.ExceptionObject.ToString());
        DispatcherUnhandledException += (s, ex) =>
            System.IO.File.WriteAllText(crash, ex.Exception.ToString());
        base.OnStartup(e);
        var w = new MainWindow();
        w.Show();
    }
}
'@ | Set-Content "$PROJ\App.xaml.cs" -Encoding UTF8

# ── AppConfig.cs ──────────────────────────────────────────────────────────────
@'
using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
namespace ScreenTime;
public class AppConfig {
    public string PinHash { get; set; } = "9AF15B336E6A9619928537DF30B2E6A2376569FCF9D7E773ECCEDE65606529A0"; // 0000
    public int DailyLimitMinutes { get; set; } = 120;
    public string AllowedStart { get; set; } = "07:00";
    public string AllowedEnd   { get; set; } = "22:00";
    public bool Enabled        { get; set; } = true;
    public int WarningMinutes  { get; set; } = 5;
    public List<string> BlockedApps { get; set; } = new();
    public Dictionary<string,int> AppLimits { get; set; } = new();
    public bool DowntimeEnabled { get; set; } = false;
    public bool DailyLimitEnabled { get; set; } = true;
    public bool WarningEnabled { get; set; } = true;
}
public class DayUsage {
    public int TotalSeconds { get; set; } = 0;
    public Dictionary<string,int> AppSeconds { get; set; } = new();
}
public static class Storage {
    private static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),"ScreenTimeApp");
    private static readonly string CfgPath  = Path.Combine(Dir,"config.json");
    private static readonly string UsagePath = Path.Combine(Dir,"usage.json");
    private static readonly string LogPath   = Path.Combine(Dir,"log.txt");
    static Storage() { Directory.CreateDirectory(Dir); }
    public static AppConfig LoadConfig() {
        if (!File.Exists(CfgPath)) return new AppConfig();
        try { return JsonSerializer.Deserialize<AppConfig>(File.ReadAllText(CfgPath)) ?? new(); } catch { return new(); }
    }
    public static void SaveConfig(AppConfig c) => File.WriteAllText(CfgPath, JsonSerializer.Serialize(c));
    public static Dictionary<string,DayUsage> LoadUsage() {
        if (!File.Exists(UsagePath)) return new();
        try { return JsonSerializer.Deserialize<Dictionary<string,DayUsage>>(File.ReadAllText(UsagePath)) ?? new(); } catch { return new(); }
    }
    public static void SaveUsage(Dictionary<string,DayUsage> u) => File.WriteAllText(UsagePath, JsonSerializer.Serialize(u));
    public static string TodayKey() => DateTime.Today.ToString("yyyy-MM-dd");
    public static DayUsage GetToday(Dictionary<string,DayUsage> u) {
        if (!u.ContainsKey(TodayKey())) u[TodayKey()] = new DayUsage();
        return u[TodayKey()];
    }
    public static void AddUsage(string exe, int seconds) {
        var u = LoadUsage(); var d = GetToday(u);
        d.TotalSeconds += seconds;
        if (!d.AppSeconds.ContainsKey(exe)) d.AppSeconds[exe] = 0;
        d.AppSeconds[exe] += seconds;
        SaveUsage(u);
    }
    public static int MinsLeftOverall(AppConfig cfg, DayUsage d) => Math.Max(0, cfg.DailyLimitMinutes - d.TotalSeconds/60);
    public static int MinsLeftApp(AppConfig cfg, DayUsage d, string exe) =>
        cfg.AppLimits.TryGetValue(exe, out int lm) ? Math.Max(0, lm - (d.AppSeconds.TryGetValue(exe,out int s)?s:0)/60) : int.MaxValue;
    public static bool TimeInRange(AppConfig cfg) {
        if (!cfg.DowntimeEnabled) return true;
        var now = TimeOnly.FromDateTime(DateTime.Now);
        if (!TimeOnly.TryParseExact(cfg.AllowedStart,"HH:mm",out var start)) return true;
        if (!TimeOnly.TryParseExact(cfg.AllowedEnd,  "HH:mm",out var end))   return true;
        return start <= end ? now >= start && now <= end : now >= start || now <= end;
    }
    public static string HashPin(string pin) {
        var b = SHA256.HashData(Encoding.UTF8.GetBytes(pin));
        return Convert.ToHexString(b);
    }
    public static void Log(string msg) {
        try { File.AppendAllText(LogPath, $"[{DateTime.Now:HH:mm:ss}] {msg}\n"); } catch {}
    }
}
'@ | Set-Content "$PROJ\AppConfig.cs" -Encoding UTF8
# ── MainWindow.xaml ───────────────────────────────────────────────────────────
@'
<Window x:Class="ScreenTime.MainWindow"
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Screen Time" Width="700" Height="600" MinWidth="600" MinHeight="500"
        Background="#0F1117" WindowStartupLocation="CenterScreen">
  <Window.Resources>
    <Style TargetType="TabControl"><Setter Property="Background" Value="#0F1117"/><Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="0"/></Style>
    <Style TargetType="TabItem">
      <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="#8888AA"/>
      <Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="14,10"/>
      <Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="12"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TabItem">
        <Border x:Name="Bd" Background="Transparent" CornerRadius="6" Padding="{TemplateBinding Padding}" Margin="2,4">
          <ContentPresenter ContentSource="Header" HorizontalAlignment="Center" VerticalAlignment="Center"
                            TextBlock.Foreground="{TemplateBinding Foreground}"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsSelected" Value="True">
            <Setter TargetName="Bd" Property="Background" Value="#6C63FF"/>
            <Setter Property="Foreground" Value="White"/>
          </Trigger>
          <Trigger Property="IsMouseOver" Value="True">
            <Setter TargetName="Bd" Property="Background" Value="#252840"/>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="#0F1117"/><Setter Property="Foreground" Value="#EEEEFF"/>
      <Setter Property="BorderBrush" Value="#2A2D45"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="8,6"/><Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/><Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#EEEEFF"/><Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
    </Style>
    <Style x:Key="PrimaryBtn" TargetType="Button">
      <Setter Property="Background" Value="#FF4F6D"/><Setter Property="Foreground" Value="White"/>
      <Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="16,8"/>
      <Setter Property="FontFamily" Value="Segoe UI Semibold"/><Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Accent2Btn" TargetType="Button" BasedOn="{StaticResource PrimaryBtn}"><Setter Property="Background" Value="#6C63FF"/></Style>
    <Style x:Key="GreenBtn"   TargetType="Button" BasedOn="{StaticResource PrimaryBtn}"><Setter Property="Background" Value="#4ECCA3"/><Setter Property="Foreground" Value="#0F1117"/></Style>
    <Style x:Key="GhostBtn"   TargetType="Button" BasedOn="{StaticResource PrimaryBtn}"><Setter Property="Background" Value="#252840"/></Style>
    <Style x:Key="Card"   TargetType="Border"><Setter Property="Background" Value="#1A1D2E"/><Setter Property="CornerRadius" Value="10"/><Setter Property="Padding" Value="22,18"/><Setter Property="Margin" Value="0,0,0,12"/></Style>
    <Style x:Key="SLbl"   TargetType="TextBlock"><Setter Property="FontFamily" Value="Segoe UI Semibold"/><Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="#EEEEFF"/><Setter Property="Margin" Value="0,0,0,10"/></Style>
    <Style x:Key="MLbl"   TargetType="TextBlock"><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="11"/><Setter Property="Foreground" Value="#8888AA"/></Style>
    <Style x:Key="FLbl"   TargetType="TextBlock"><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="12"/><Setter Property="Foreground" Value="#EEEEFF"/><Setter Property="VerticalAlignment" Value="Center"/><Setter Property="Margin" Value="0,0,10,0"/></Style>
  </Window.Resources>
  <Grid x:Name="ContentGrid">
    <Grid.RowDefinitions><RowDefinition Height="56"/><RowDefinition Height="*"/></Grid.RowDefinitions>
    <Border Grid.Row="0" Background="#13162A">
      <Grid Margin="24,0">
        <TextBlock Text="&#x23F0;  Screen Time" VerticalAlignment="Center" FontFamily="Segoe UI Light" FontSize="22" Foreground="#EEEEFF"/>
        <TextBlock Text="Dashboard" VerticalAlignment="Center" HorizontalAlignment="Right" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA"/>
      </Grid>
    </Border>
    <TabControl Grid.Row="1" SelectionChanged="Tab_SelectionChanged">

      <TabItem Header="  Overview  ">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20,16">
          <Border Style="{StaticResource Card}"><StackPanel>
            <TextBlock Text="Today's Screen Time" Style="{StaticResource SLbl}" HorizontalAlignment="Center"/>
            <TextBlock x:Name="UsedMinutesBlock" Text="0" FontFamily="Segoe UI Light" FontSize="64" Foreground="#FF4F6D" HorizontalAlignment="Center"/>
            <TextBlock Text="minutes used" Style="{StaticResource MLbl}" HorizontalAlignment="Center" Margin="0,0,0,16"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
              <Border Background="#0F1117" CornerRadius="8" Padding="24,12" Margin="0,0,12,0"><StackPanel>
                <TextBlock x:Name="RemainingBlock" Text="--" FontFamily="Segoe UI Semibold" FontSize="20" Foreground="#4ECCA3" HorizontalAlignment="Center"/>
                <TextBlock Text="Remaining" Style="{StaticResource MLbl}" HorizontalAlignment="Center"/>
              </StackPanel></Border>
              <Border Background="#0F1117" CornerRadius="8" Padding="24,12"><StackPanel>
                <TextBlock x:Name="LimitBlock" Text="--" FontFamily="Segoe UI Semibold" FontSize="20" Foreground="#6C63FF" HorizontalAlignment="Center"/>
                <TextBlock Text="Daily Limit" Style="{StaticResource MLbl}" HorizontalAlignment="Center"/>
              </StackPanel></Border>
            </StackPanel>
          </StackPanel></Border>
          <StackPanel Orientation="Horizontal" Margin="0,0,0,16">
            <Button Content="+ Add Time" Style="{StaticResource Accent2Btn}" Click="AddTimeOverall_Click" Margin="0,0,8,0"/>
            <Button Content="Reset Today" Style="{StaticResource PrimaryBtn}" Click="ResetToday_Click"/>
          </StackPanel>
          <TextBlock Text="App Usage Today" Style="{StaticResource SLbl}"/>
          <StackPanel x:Name="AppUsagePanel"/>
        </StackPanel></ScrollViewer>
      </TabItem>

      <TabItem Header="  App Limits  ">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20,16">
          <TextBlock Text="Set a daily time limit per app." Style="{StaticResource MLbl}" Margin="0,0,0,12"/>
          <Border Style="{StaticResource Card}"><StackPanel>
            <TextBlock Text="Add App Limit" Style="{StaticResource SLbl}"/>
            <WrapPanel>
              <TextBlock Text="App (.exe):" Style="{StaticResource FLbl}"/>
              <TextBox x:Name="LimitExeBox" Width="140" Margin="0,0,12,0"/>
              <TextBlock Text="Minutes/day:" Style="{StaticResource FLbl}"/>
              <TextBox x:Name="LimitMinsBox" Width="60" Text="60" Margin="0,0,12,0"/>
              <Button Content="+ Add" Style="{StaticResource GreenBtn}" Click="AddLimit_Click" Margin="0,0,8,0"/>
              <Button Content="Pick Running App" Style="{StaticResource Accent2Btn}" Click="PickRunningForLimit_Click"/>
            </WrapPanel>
          </StackPanel></Border>
          <TextBlock Text="Current Limits" Style="{StaticResource SLbl}"/>
          <StackPanel x:Name="LimitsPanel"/>
        </StackPanel></ScrollViewer>
      </TabItem>

      <TabItem Header="  Blocked Apps  ">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20,16">
          <TextBlock Text="These apps are immediately closed when launched." Style="{StaticResource MLbl}" Margin="0,0,0,12"/>
          <Border Style="{StaticResource Card}"><StackPanel>
            <TextBlock Text="Block an App" Style="{StaticResource SLbl}"/>
            <WrapPanel>
              <TextBlock Text="App (.exe):" Style="{StaticResource FLbl}"/>
              <TextBox x:Name="BlockExeBox" Width="160" Margin="0,0,12,0"/>
              <Button Content="Block App" Style="{StaticResource PrimaryBtn}" Click="AddBlocked_Click" Margin="0,0,8,0"/>
              <Button Content="Pick Running App" Style="{StaticResource Accent2Btn}" Click="PickRunningForBlock_Click"/>
            </WrapPanel>
          </StackPanel></Border>
          <TextBlock Text="Blocked Apps" Style="{StaticResource SLbl}"/>
          <StackPanel x:Name="BlockedPanel"/>
        </StackPanel></ScrollViewer>
      </TabItem>

      <TabItem Header="  Downtime  ">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20,16">
          <TextBlock Text="Schedules &amp; Limits" FontFamily="Segoe UI Semibold" FontSize="18" Foreground="#EEEEFF" Margin="0,0,0,4"/>
          <TextBlock Text="Control when and how long the screen can be used." FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,0,0,20"/>

          <!-- Daily Limit Card -->
          <Border Background="#1A1D2E" CornerRadius="12" Padding="22,18" Margin="0,0,0,12">
            <StackPanel>
              <Grid Margin="0,0,0,14">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" VerticalAlignment="Center">
                  <TextBlock Text="Daily Time Limit" FontFamily="Segoe UI Semibold" FontSize="14" Foreground="#EEEEFF"/>
                  <TextBlock Text="Enforce a maximum usage per day" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,2,0,0"/>
                </StackPanel>
                <Canvas x:Name="DailyToggle" Grid.Column="1" Width="46" Height="26"
                        Cursor="Hand" MouseLeftButtonUp="DailyToggle_Click" VerticalAlignment="Center">
                  <Rectangle x:Name="DailyTrack" Width="46" Height="26" RadiusX="13" RadiusY="13" Fill="#3A3D55"/>
                  <Ellipse x:Name="DailyThumb" Width="20" Height="20" Fill="White" Canvas.Left="3" Canvas.Top="3">
                    <Ellipse.Effect><DropShadowEffect ShadowDepth="1" BlurRadius="4" Opacity="0.3" Color="Black"/></Ellipse.Effect>
                  </Ellipse>
                </Canvas>
              </Grid>
              <Border x:Name="DailyLimitContent">
                <StackPanel Orientation="Horizontal">
                  <Border Background="#0F1117" CornerRadius="8" Padding="16,10" Margin="0,0,12,0">
                    <StackPanel>
                      <TextBlock Text="LIMIT" FontFamily="Segoe UI Semibold" FontSize="9" Foreground="#6C63FF" Margin="0,0,0,4"/>
                      <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBox x:Name="DailyLimitBox" Width="52" FontSize="20" FontFamily="Segoe UI Light"
                                 Background="Transparent" Foreground="#EEEEFF" BorderThickness="0"
                                 VerticalContentAlignment="Center" Padding="0"/>
                        <TextBlock Text="min" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" VerticalAlignment="Bottom" Margin="4,0,0,3"/>
                      </StackPanel>
                    </StackPanel>
                  </Border>
                  <Border Background="#0F1117" CornerRadius="8" Padding="16,10">
                    <StackPanel>
                      <TextBlock Text="EQUALS" FontFamily="Segoe UI Semibold" FontSize="9" Foreground="#4ECCA3" Margin="0,0,0,4"/>
                      <TextBlock x:Name="DailyHoursBlock" Text="2h 0m" FontFamily="Segoe UI Light" FontSize="20" Foreground="#EEEEFF"/>
                    </StackPanel>
                  </Border>
                </StackPanel>
              </Border>
            </StackPanel>
          </Border>

          <!-- Downtime Card -->
          <Border Background="#1A1D2E" CornerRadius="12" Padding="22,18" Margin="0,0,0,16">
            <StackPanel>
              <Grid Margin="0,0,0,14">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" VerticalAlignment="Center">
                  <TextBlock Text="Downtime Schedule" FontFamily="Segoe UI Semibold" FontSize="14" Foreground="#EEEEFF"/>
                  <TextBlock Text="Block all apps outside the allowed window" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,2,0,0"/>
                </StackPanel>
                <Canvas x:Name="DowntimeToggle" Grid.Column="1" Width="46" Height="26"
                        Cursor="Hand" MouseLeftButtonUp="DowntimeToggle_Click" VerticalAlignment="Center">
                  <Rectangle x:Name="DowntimeTrack" Width="46" Height="26" RadiusX="13" RadiusY="13" Fill="#3A3D55"/>
                  <Ellipse x:Name="DowntimeThumb" Width="20" Height="20" Fill="White" Canvas.Left="3" Canvas.Top="3">
                    <Ellipse.Effect><DropShadowEffect ShadowDepth="1" BlurRadius="4" Opacity="0.3" Color="Black"/></Ellipse.Effect>
                  </Ellipse>
                </Canvas>
              </Grid>
              <Border x:Name="DowntimeContent">
                <StackPanel>
                  <TextBlock Text="ALLOWED HOURS" FontFamily="Segoe UI Semibold" FontSize="9" Foreground="#FF4F6D" Margin="0,0,0,10"/>
                  <StackPanel Orientation="Horizontal">
                    <Border Background="#0F1117" CornerRadius="8" Padding="16,10" Margin="0,0,10,0">
                      <StackPanel>
                        <TextBlock Text="FROM" FontFamily="Segoe UI Semibold" FontSize="9" Foreground="#8888AA" Margin="0,0,0,4"/>
                        <TextBox x:Name="StartBox" Width="70" FontSize="18" FontFamily="Segoe UI Light"
                                 Background="Transparent" Foreground="#EEEEFF" BorderThickness="0"
                                 VerticalContentAlignment="Center" Padding="0"/>
                      </StackPanel>
                    </Border>
                    <TextBlock Text="&#x2192;" FontSize="18" Foreground="#3A3D55" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <Border Background="#0F1117" CornerRadius="8" Padding="16,10">
                      <StackPanel>
                        <TextBlock Text="TO" FontFamily="Segoe UI Semibold" FontSize="9" Foreground="#8888AA" Margin="0,0,0,4"/>
                        <TextBox x:Name="EndBox" Width="70" FontSize="18" FontFamily="Segoe UI Light"
                                 Background="Transparent" Foreground="#EEEEFF" BorderThickness="0"
                                 VerticalContentAlignment="Center" Padding="0"/>
                      </StackPanel>
                    </Border>
                  </StackPanel>
                  <TextBlock Text="" FontFamily="Segoe UI" FontSize="10" Foreground="#555577" Margin="0,8,0,0"/>
                </StackPanel>
              </Border>
            </StackPanel>
          </Border>

          <Button Content="Save All" FontFamily="Segoe UI Semibold" FontSize="13"
                  Background="#6C63FF" Foreground="White" BorderThickness="0"
                  Padding="28,12" Cursor="Hand" HorizontalAlignment="Left" Click="SaveDowntime_Click">
            <Button.Template><ControlTemplate TargetType="Button">
              <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
            </ControlTemplate></Button.Template>
          </Button>
        </StackPanel></ScrollViewer>
      </TabItem>

      <TabItem Header="  Settings  ">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20,16">
          <TextBlock Text="Settings" FontFamily="Segoe UI Semibold" FontSize="18" Foreground="#EEEEFF" Margin="0,0,0,4"/>
          <TextBlock Text="Configure enforcement and security options." FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,0,0,20"/>

          <!-- Enforcement toggle card -->
          <Border Background="#1A1D2E" CornerRadius="12" Padding="22,18" Margin="0,0,0,12">
            <StackPanel>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" VerticalAlignment="Center">
                  <TextBlock Text="Enforcement Enabled" FontFamily="Segoe UI Semibold" FontSize="14" Foreground="#EEEEFF"/>
                  <TextBlock Text="When off, no limits or blocks are applied" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,2,0,0"/>
                </StackPanel>
                <Canvas x:Name="EnabledToggle" Grid.Column="1" Width="46" Height="26"
                        Cursor="Hand" MouseLeftButtonUp="EnabledToggle_Click" VerticalAlignment="Center">
                  <Rectangle x:Name="EnabledTrack" Width="46" Height="26" RadiusX="13" RadiusY="13" Fill="#6C63FF"/>
                  <Ellipse x:Name="EnabledThumb" Width="20" Height="20" Fill="White" Canvas.Left="23" Canvas.Top="3">
                    <Ellipse.Effect><DropShadowEffect ShadowDepth="1" BlurRadius="4" Opacity="0.3" Color="Black"/></Ellipse.Effect>
                  </Ellipse>
                </Canvas>
              </Grid>
            </StackPanel>
          </Border>

          <!-- Run at startup toggle card -->
          <Border Background="#1A1D2E" CornerRadius="12" Padding="22,18" Margin="0,0,0,12">
            <StackPanel>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" VerticalAlignment="Center">
                  <TextBlock Text="Run at Windows Startup" FontFamily="Segoe UI Semibold" FontSize="14" Foreground="#EEEEFF"/>
                  <TextBlock Text="Start enforcement automatically when Windows boots" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,2,0,0"/>
                </StackPanel>
                <Canvas x:Name="StartupToggle" Grid.Column="1" Width="46" Height="26"
                        Cursor="Hand" MouseLeftButtonUp="StartupToggle_Click" VerticalAlignment="Center">
                  <Rectangle x:Name="StartupTrack" Width="46" Height="26" RadiusX="13" RadiusY="13" Fill="#3A3D55"/>
                  <Ellipse x:Name="StartupThumb" Width="20" Height="20" Fill="White" Canvas.Left="3" Canvas.Top="3">
                    <Ellipse.Effect><DropShadowEffect ShadowDepth="1" BlurRadius="4" Opacity="0.3" Color="Black"/></Ellipse.Effect>
                  </Ellipse>
                </Canvas>
              </Grid>
            </StackPanel>
          </Border>

          <!-- Warning notification card -->
          <Border Background="#1A1D2E" CornerRadius="12" Padding="22,18" Margin="0,0,0,12">
            <StackPanel>
              <Grid Margin="0,0,0,14">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" VerticalAlignment="Center">
                  <TextBlock Text="Warning Notification" FontFamily="Segoe UI Semibold" FontSize="14" Foreground="#EEEEFF"/>
                  <TextBlock Text="Show a warning before time runs out" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,2,0,0"/>
                </StackPanel>
                <Canvas x:Name="WarnToggle" Grid.Column="1" Width="46" Height="26"
                        Cursor="Hand" MouseLeftButtonUp="WarnToggle_Click" VerticalAlignment="Center">
                  <Rectangle x:Name="WarnTrack" Width="46" Height="26" RadiusX="13" RadiusY="13" Fill="#6C63FF"/>
                  <Ellipse x:Name="WarnThumb" Width="20" Height="20" Fill="White" Canvas.Left="23" Canvas.Top="3">
                    <Ellipse.Effect><DropShadowEffect ShadowDepth="1" BlurRadius="4" Opacity="0.3" Color="Black"/></Ellipse.Effect>
                  </Ellipse>
                </Canvas>
              </Grid>
              <Border x:Name="WarnContent">
                <StackPanel Orientation="Horizontal">
                  <Border Background="#0F1117" CornerRadius="8" Padding="16,10">
                    <StackPanel>
                      <TextBlock Text="WARN WHEN" FontFamily="Segoe UI Semibold" FontSize="9" Foreground="#FF4F6D" Margin="0,0,0,4"/>
                      <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBox x:Name="WarnBox" Width="52" FontSize="20" FontFamily="Segoe UI Light"
                                 Background="Transparent" Foreground="#EEEEFF" BorderThickness="0"
                                 VerticalContentAlignment="Center" Padding="0"/>
                        <TextBlock Text="min left" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" VerticalAlignment="Bottom" Margin="4,0,0,3"/>
                      </StackPanel>
                    </StackPanel>
                  </Border>
                </StackPanel>
              </Border>
            </StackPanel>
          </Border>

          <Button Content="Save Settings" FontFamily="Segoe UI Semibold" FontSize="13"
                  Background="#6C63FF" Foreground="White" BorderThickness="0"
                  Padding="28,12" Cursor="Hand" HorizontalAlignment="Left" Click="SaveSettings_Click" Margin="0,0,0,20">
            <Button.Template><ControlTemplate TargetType="Button">
              <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
            </ControlTemplate></Button.Template>
          </Button>

          <!-- Security card -->
          <Border Background="#1A1D2E" CornerRadius="12" Padding="22,18">
            <StackPanel>
              <TextBlock Text="Security" FontFamily="Segoe UI Semibold" FontSize="14" Foreground="#EEEEFF" Margin="0,0,0,2"/>
              <TextBlock Text="Manage your parent PIN" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" Margin="0,0,0,14"/>
              <Button Content="Change PIN" FontFamily="Segoe UI Semibold" FontSize="13"
                      Background="#252840" Foreground="#EEEEFF" BorderThickness="0"
                      Padding="20,10" Cursor="Hand" HorizontalAlignment="Left" Click="ChangePin_Click">
                <Button.Template><ControlTemplate TargetType="Button">
                  <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                    <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                </ControlTemplate></Button.Template>
              </Button>
            </StackPanel>
          </Border>

        </StackPanel></ScrollViewer>
      </TabItem>

    </TabControl>

    <!-- Overlay for PIN/Change PIN dialogs -->
    <Grid x:Name="OverlayGrid" Visibility="Collapsed" Grid.RowSpan="2" IsHitTestVisible="False">
      <Border Background="#CC0F1117"/>
      <Border x:Name="OverlayCard" Background="#1A1D2E" CornerRadius="16" Padding="40,36"
              HorizontalAlignment="Center" VerticalAlignment="Center" MinWidth="360">
        <StackPanel>
          <TextBlock x:Name="OverlayTitle" FontFamily="Segoe UI Light" FontSize="22" Foreground="White"
                     HorizontalAlignment="Center" Margin="0,0,0,6"/>
          <TextBlock x:Name="OverlaySubtitle" FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA"
                     HorizontalAlignment="Center" Margin="0,0,0,24" TextWrapping="Wrap" TextAlignment="Center"/>
          <StackPanel x:Name="OverlayFields"/>
          <Button x:Name="OverlayBtn" Content="Confirm" Margin="0,20,0,0"
                  FontFamily="Segoe UI Semibold" FontSize="13"
                  Background="#FF4F6D" Foreground="White" BorderThickness="0"
                  Padding="0,14" Cursor="Hand" Click="OverlayConfirm_Click">
            <Button.Template><ControlTemplate TargetType="Button">
              <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
            </ControlTemplate></Button.Template>
          </Button>
          <Button Content="Cancel" Margin="0,8,0,0"
                  FontFamily="Segoe UI" FontSize="12"
                  Background="Transparent" Foreground="#8888AA" BorderThickness="0"
                  Padding="0,8" Cursor="Hand" Click="OverlayCancel_Click">
            <Button.Template><ControlTemplate TargetType="Button">
              <Border Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
            </ControlTemplate></Button.Template>
          </Button>
          <TextBlock x:Name="OverlayErr" Foreground="#FF4F6D" FontSize="11"
                     FontFamily="Segoe UI" HorizontalAlignment="Center"
                     Margin="0,8,0,0" Visibility="Collapsed"/>
        </StackPanel>
      </Border>
    </Grid>

  </Grid>
</Window>
'@ | Set-Content "$PROJ\MainWindow.xaml" -Encoding UTF8

# ── MainWindow.xaml.cs ────────────────────────────────────────────────────────
@'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Text.Json;
using Microsoft.Win32;
namespace ScreenTime;
public partial class MainWindow : Window {
    private System.Windows.Threading.DispatcherTimer _timer = new();
    private int _lastTab = -1;
    private System.Windows.Threading.DispatcherTimer _inactivityTimer = new();
    private string _overlayMode = "";
    private List<System.Windows.Controls.PasswordBox> _overlayBoxes = new();
    public MainWindow() {
        InitializeComponent();
        ContentGrid.Visibility = Visibility.Hidden;
        Loaded += (_, _) => {
            var cfg = Storage.LoadConfig();
            if (string.IsNullOrEmpty(cfg.PinHash)) ShowSetupPin(); else ShowLogin();
        };
    }
    private void ShowSetupPin() {
        var cfg = Storage.LoadConfig(); cfg.PinHash = Storage.HashPin("0000"); Storage.SaveConfig(cfg);
        var d = new LoginWindow(); if (d.ShowDialog()!=true){Close();return;} AfterAuth();
    }
    private void ShowLogin() { var d = new LoginWindow(); if (d.ShowDialog()!=true){Close();return;} AfterAuth(); }
    private void AfterAuth() {
        LoadAll(); EnsureServiceRunning(); SetupTray();
        ContentGrid.Visibility = Visibility.Visible;
        _timer = new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromSeconds(8)};
        _timer.Tick += (_,_) => RefreshOverview(); _timer.Start(); RefreshOverview();
        _inactivityTimer = new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromMinutes(1)};
        _inactivityTimer.Tick += (_,_) => { _inactivityTimer.Stop(); ShowLockOverlay(); };
        _inactivityTimer.Start();
        MouseMove += (_,_) => ResetInactivity();
        KeyDown  += (_,_) => ResetInactivity();
    }
    private void ResetInactivity() { _inactivityTimer.Stop(); _inactivityTimer.Start(); }
    private void ShowLockOverlay() {
        _overlayMode = "lock";
        OverlayTitle.Text = "Session Locked";
        OverlaySubtitle.Text = "Enter your PIN to continue.";
        OverlayBtn.Content = "Unlock"; OverlayErr.Visibility = Visibility.Collapsed;
        OverlayFields.Children.Clear(); _overlayBoxes.Clear();
        var pb = AddPinBox("PIN"); _overlayBoxes.Add(pb);
        OverlayGrid.Visibility = Visibility.Visible; OverlayGrid.IsHitTestVisible = true; pb.Focus();
    }
    private void ShowChangePinOverlay() {
        _overlayMode = "changepin";
        OverlayTitle.Text = "Change PIN";
        OverlaySubtitle.Text = "Fill in all three fields then click Confirm.";
        OverlayBtn.Content = "Confirm"; OverlayErr.Visibility = Visibility.Collapsed;
        OverlayFields.Children.Clear(); _overlayBoxes.Clear();
        var pb1 = AddPinBox("Current PIN");
        var pb2 = AddPinBox("New PIN (min 4)");
        var pb3 = AddPinBox("Confirm new PIN");
        _overlayBoxes.Add(pb1); _overlayBoxes.Add(pb2); _overlayBoxes.Add(pb3);
        OverlayGrid.Visibility = Visibility.Visible; OverlayGrid.IsHitTestVisible = true; pb1.Focus();
    }
    private System.Windows.Controls.PasswordBox AddPinBox(string label) {
        var sp = new StackPanel{Margin=new Thickness(0,0,0,12)};
        sp.Children.Add(new TextBlock{Text=label,FontFamily=new FontFamily("Segoe UI"),FontSize=12,Foreground=B("8888AA"),Margin=new Thickness(0,0,0,4)});
        var pb = new System.Windows.Controls.PasswordBox{FontSize=16,Background=B("0F1117"),Foreground=B("EEEEFF"),BorderBrush=B("2A2D45"),Padding=new Thickness(10,8,10,8)};
        pb.KeyDown += (s,e) => { if(e.Key==System.Windows.Input.Key.Enter) OverlayConfirm_Click(this,new RoutedEventArgs()); };
        sp.Children.Add(pb);
        OverlayFields.Children.Add(sp);
        return pb;
    }
    private void OverlayConfirm_Click(object s, RoutedEventArgs e) {
        OverlayErr.Visibility = Visibility.Collapsed;
        if (_overlayMode == "lock") {
            if (Storage.HashPin(_overlayBoxes[0].Password) != Storage.LoadConfig().PinHash) {
                OverlayErr.Text = "Incorrect PIN."; OverlayErr.Visibility = Visibility.Visible;
                _overlayBoxes[0].Clear(); return;
            }
            OverlayGrid.Visibility = Visibility.Collapsed; OverlayGrid.IsHitTestVisible = false; ResetInactivity();
        } else if (_overlayMode == "changepin") {
            if (Storage.HashPin(_overlayBoxes[0].Password) != Storage.LoadConfig().PinHash) {
                OverlayErr.Text = "Incorrect current PIN."; OverlayErr.Visibility = Visibility.Visible; return;
            }
            if (_overlayBoxes[1].Password.Length < 4) {
                OverlayErr.Text = "New PIN must be at least 4 characters."; OverlayErr.Visibility = Visibility.Visible; return;
            }
            if (_overlayBoxes[1].Password != _overlayBoxes[2].Password) {
                OverlayErr.Text = "New PINs don't match."; OverlayErr.Visibility = Visibility.Visible; return;
            }
            var cfg = Storage.LoadConfig(); cfg.PinHash = Storage.HashPin(_overlayBoxes[1].Password); Storage.SaveConfig(cfg);
            OverlayGrid.Visibility = Visibility.Collapsed; OverlayGrid.IsHitTestVisible = false; Info("PIN changed successfully.");
        }
    }
    private void OverlayCancel_Click(object s, RoutedEventArgs e) {
        if (_overlayMode == "lock") { ShowLockOverlay(); return; } // can't cancel lock
        OverlayGrid.Visibility = Visibility.Collapsed; OverlayGrid.IsHitTestVisible = false;
    }
    private void LoadAll() {
        var c = Storage.LoadConfig();
        StartBox.Text=c.AllowedStart; EndBox.Text=c.AllowedEnd;
        DailyLimitBox.Text=c.DailyLimitMinutes.ToString();
        DailyLimitBox.TextChanged+=(_,_)=>UpdateDailyHours();
        _enabledOn=c.Enabled; _startupOn=InStartup(); _warnOn=c.WarningEnabled; WarnBox.Text=c.WarningMinutes.ToString();
        SetToggle(EnabledTrack, EnabledThumb, null, _enabledOn);
        SetToggle(StartupTrack, StartupThumb, null, _startupOn);
        SetToggle(WarnTrack, WarnThumb, WarnContent, _warnOn);
        SetToggle(DailyTrack, DailyThumb, DailyLimitContent, c.DailyLimitEnabled);
        SetToggle(DowntimeTrack, DowntimeThumb, DowntimeContent, c.DowntimeEnabled);
        UpdateDailyHours();
        RefreshLimits(); RefreshBlocked();
    }
    private void UpdateDailyHours() {
        if (int.TryParse(DailyLimitBox.Text, out int m) && m > 0)
            DailyHoursBlock.Text = $"{m/60}h {m%60}m";
    }
    private bool _dailyOn = true;
    private bool _downtimeOn = false;
    private bool _enabledOn = true;
    private bool _startupOn = false;
    private bool _warnOn = true;
    private void SetToggle(System.Windows.Shapes.Rectangle track, System.Windows.Shapes.Ellipse thumb, Border? content, bool on) {
        if (track.Name == "DailyTrack") _dailyOn = on;
        else if (track.Name == "DowntimeTrack") _downtimeOn = on;
        else if (track.Name == "EnabledTrack") _enabledOn = on;
        else if (track.Name == "StartupTrack") _startupOn = on;
        else if (track.Name == "WarnTrack") _warnOn = on;
        track.Fill = on ? new SolidColorBrush(Color.FromRgb(0x6C,0x63,0xFF)) : new SolidColorBrush(Color.FromRgb(0x3A,0x3D,0x55));
        System.Windows.Controls.Canvas.SetLeft(thumb, on ? 23 : 3);
        if (content != null) { content.Opacity = on ? 1.0 : 0.5; content.IsHitTestVisible = on; }
    }
    private void DailyToggle_Click(object s, System.Windows.Input.MouseButtonEventArgs e) {
        _dailyOn = !_dailyOn; SetToggle(DailyTrack, DailyThumb, DailyLimitContent, _dailyOn);
    }
    private void DowntimeToggle_Click(object s, System.Windows.Input.MouseButtonEventArgs e) {
        _downtimeOn = !_downtimeOn; SetToggle(DowntimeTrack, DowntimeThumb, DowntimeContent, _downtimeOn);
    }
    private void EnabledToggle_Click(object s, System.Windows.Input.MouseButtonEventArgs e) {
        _enabledOn = !_enabledOn; SetToggle(EnabledTrack, EnabledThumb, null, _enabledOn);
    }
    private void WarnToggle_Click(object s, System.Windows.Input.MouseButtonEventArgs e) {
        _warnOn = !_warnOn; SetToggle(WarnTrack, WarnThumb, WarnContent, _warnOn);
    }
    private void StartupToggle_Click(object s, System.Windows.Input.MouseButtonEventArgs e) {
        _startupOn = !_startupOn; SetToggle(StartupTrack, StartupThumb, null, _startupOn);
        SetStartup(_startupOn);
    }
    private void Tab_SelectionChanged(object s, SelectionChangedEventArgs e) {
        if (_lastTab == 3) AutoSaveDowntime();
        if (s is TabControl tc) _lastTab = tc.SelectedIndex;
    }
    private void AutoSaveDowntime() {
        if (!TimeOnly.TryParseExact(StartBox.Text.Trim(),"HH:mm",out _)||!TimeOnly.TryParseExact(EndBox.Text.Trim(),"HH:mm",out _)) return;
        if (!int.TryParse(DailyLimitBox.Text,out int m)||m<1||m>1440) return;
        var cfg=Storage.LoadConfig(); cfg.AllowedStart=StartBox.Text.Trim(); cfg.AllowedEnd=EndBox.Text.Trim();
        cfg.DowntimeEnabled=_downtimeOn; cfg.DailyLimitEnabled=_dailyOn; cfg.DailyLimitMinutes=m; Storage.SaveConfig(cfg);
    }
    private void RefreshOverview() {
        var cfg=Storage.LoadConfig(); var u=Storage.LoadUsage(); var d=Storage.GetToday(u);
        int used=d.TotalSeconds/60; int rem=Storage.MinsLeftOverall(cfg,d);
        UsedMinutesBlock.Text=used.ToString(); RemainingBlock.Text=$"{rem} min"; LimitBlock.Text=$"{cfg.DailyLimitMinutes} min";
        AppUsagePanel.Children.Clear();
        var apps=d.AppSeconds.Where(kv=>kv.Value>0).OrderByDescending(kv=>kv.Value).ToList();
        if (!apps.Any()){AppUsagePanel.Children.Add(MT("No app usage recorded yet."));return;}
        foreach (var (exe,secs) in apps) {
            int mins=secs/60; cfg.AppLimits.TryGetValue(exe,out int lm);
            double pct=lm>0?Math.Min(1.0,(double)secs/(lm*60)):Math.Min(1.0,(double)mins/Math.Max(used,1));
            bool near=pct>0.8;
            var row=new Border{Background=B("1A1D2E"),CornerRadius=new CornerRadius(8),Padding=new Thickness(14,10,14,10),Margin=new Thickness(0,0,0,6)};
            var g=new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(180)});
            g.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(1,GridUnitType.Star)});
            g.ColumnDefinitions.Add(new ColumnDefinition{Width=GridLength.Auto});
            var nb=new TextBlock{Text=FE(exe),FontFamily=new FontFamily("Segoe UI"),FontSize=12,Foreground=B("EEEEFF"),VerticalAlignment=VerticalAlignment.Center};
            Grid.SetColumn(nb,0);
            var bb=new Border{Background=B("0F1117"),CornerRadius=new CornerRadius(4),Height=8,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(8,0,8,0)};
            var bf=new Border{Background=B(near?"FF4F6D":"6C63FF"),CornerRadius=new CornerRadius(4),HorizontalAlignment=HorizontalAlignment.Left,Height=8};
            bb.SizeChanged+=(_,ev)=>bf.Width=ev.NewSize.Width*pct; bb.Child=bf; Grid.SetColumn(bb,1);
            var ib=new TextBlock{Text=lm>0?$"{mins}m / {lm}m":$"{mins}m",FontFamily=new FontFamily("Segoe UI"),FontSize=11,Foreground=B("8888AA"),VerticalAlignment=VerticalAlignment.Center};
            Grid.SetColumn(ib,2);
            g.Children.Add(nb);g.Children.Add(bb);g.Children.Add(ib);row.Child=g;
            AppUsagePanel.Children.Add(row);
        }
    }
    private void AddTimeOverall_Click(object s,RoutedEventArgs e) {
        var dlg=new AddTimeDialog("overall screen time");
        if(dlg.ShowDialog()!=true)return;
        if(Storage.HashPin(dlg.Pin)!=Storage.LoadConfig().PinHash){Err("Incorrect PIN.");return;}
        Info($"{dlg.Minutes} min added. Restart the blocked app.");RefreshOverview();
    }
    private void ResetToday_Click(object s,RoutedEventArgs e) {
        var d=new PinDialog("Parent PIN to reset today:"); if(d.ShowDialog()!=true)return;
        if(Storage.HashPin(d.Pin)!=Storage.LoadConfig().PinHash){Err("Incorrect PIN.");return;}
        var u=Storage.LoadUsage();u[Storage.TodayKey()]=new DayUsage();Storage.SaveUsage(u);RefreshOverview();Info("Today reset.");
    }
    private void RefreshLimits() {
        LimitsPanel.Children.Clear(); var cfg=Storage.LoadConfig();
        if(!cfg.AppLimits.Any()){LimitsPanel.Children.Add(MT("No app limits set."));return;}
        foreach(var(exe,mins) in cfg.AppLimits.ToList())
            LimitsPanel.Children.Add(AR(FE(exe),$"{mins} min/day",B("6C63FF"),
                ()=>{var c=Storage.LoadConfig();c.AppLimits.Remove(exe);Storage.SaveConfig(c);RefreshLimits();},
                ()=>AddTimeApp(exe)));
    }
    private void AddLimit_Click(object s,RoutedEventArgs e) {
        var exe=NE(LimitExeBox.Text); if(string.IsNullOrEmpty(exe)){Err("Enter exe name.");return;}
        if(!int.TryParse(LimitMinsBox.Text,out int mins)||mins<1||mins>1440){Err("Enter minutes 1-1440.");return;}
        var cfg=Storage.LoadConfig();cfg.AppLimits[exe]=mins;Storage.SaveConfig(cfg);LimitExeBox.Clear();RefreshLimits();
    }
    private void PickRunningForLimit_Click(object s,RoutedEventArgs e){var d=new PickProcessWindow();if(d.ShowDialog()==true)LimitExeBox.Text=d.SelectedExe;}
    private void AddTimeApp(string exe) {
        var dlg=new AddTimeDialog(exe);
        if(dlg.ShowDialog()!=true)return;
        if(Storage.HashPin(dlg.Pin)!=Storage.LoadConfig().PinHash){Err("Incorrect PIN.");return;}
        Info($"{dlg.Minutes} min added for {exe}. Restart the app.");
    }
    private void RefreshBlocked() {
        BlockedPanel.Children.Clear(); var cfg=Storage.LoadConfig();
        if(!cfg.BlockedApps.Any()){BlockedPanel.Children.Add(MT("No apps blocked."));return;}
        foreach(var exe in cfg.BlockedApps.ToList())
            BlockedPanel.Children.Add(AR("[BLOCKED] "+FE(exe),exe,B("FF4F6D"),
                ()=>{var c=Storage.LoadConfig();c.BlockedApps.Remove(exe);Storage.SaveConfig(c);RefreshBlocked();},
                null,"Unblock",B("4ECCA3")));
    }
    private void AddBlocked_Click(object s,RoutedEventArgs e) {
        var exe=NE(BlockExeBox.Text);if(string.IsNullOrEmpty(exe)){Err("Enter exe name.");return;}
        var cfg=Storage.LoadConfig();if(!cfg.BlockedApps.Contains(exe))cfg.BlockedApps.Add(exe);Storage.SaveConfig(cfg);BlockExeBox.Clear();RefreshBlocked();
    }
    private void PickRunningForBlock_Click(object s,RoutedEventArgs e){var d=new PickProcessWindow();if(d.ShowDialog()==true)BlockExeBox.Text=d.SelectedExe;}
    private void SaveDowntime_Click(object s,RoutedEventArgs e) {
        if(!TimeOnly.TryParseExact(StartBox.Text.Trim(),"HH:mm",out _)||!TimeOnly.TryParseExact(EndBox.Text.Trim(),"HH:mm",out _)){Err("Use HH:MM format.");return;}
        if(!int.TryParse(DailyLimitBox.Text,out int m)||m<1||m>1440){Err("Enter minutes 1-1440.");return;}
        var cfg=Storage.LoadConfig(); cfg.AllowedStart=StartBox.Text.Trim(); cfg.AllowedEnd=EndBox.Text.Trim();
        cfg.DowntimeEnabled=_downtimeOn; cfg.DailyLimitEnabled=_dailyOn; cfg.DailyLimitMinutes=m; Storage.SaveConfig(cfg);
        Info("Saved.");RefreshOverview();
    }
    private void SaveSettings_Click(object s,RoutedEventArgs e) {
        if(!int.TryParse(WarnBox.Text,out int w)){Err("Enter valid warning minutes.");return;}
        var cfg=Storage.LoadConfig(); cfg.Enabled=_enabledOn; cfg.WarningMinutes=w; cfg.WarningEnabled=_warnOn;
        Storage.SaveConfig(cfg); Info("Settings saved.");
    }
    private void ChangePin_Click(object s,RoutedEventArgs e) => ShowChangePinOverlay();
    private static Border AR(string name,string sub,SolidColorBrush sc,Action onRemove,Action? onAddTime,string rl="Remove",SolidColorBrush? rc=null) {
        rc??=B("FF4F6D");
        var row=new Border{Background=B("1A1D2E"),CornerRadius=new CornerRadius(8),Padding=new Thickness(14,10,14,10),Margin=new Thickness(0,0,0,6)};
        var g=new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(1,GridUnitType.Star)});
        g.ColumnDefinitions.Add(new ColumnDefinition{Width=GridLength.Auto});
        var left=new StackPanel{VerticalAlignment=VerticalAlignment.Center};
        left.Children.Add(new TextBlock{Text=name,FontFamily=new FontFamily("Segoe UI Semibold"),FontSize=13,Foreground=B("EEEEFF")});
        left.Children.Add(new TextBlock{Text=sub,FontFamily=new FontFamily("Segoe UI"),FontSize=11,Foreground=sc});
        Grid.SetColumn(left,0);
        var btns=new StackPanel{Orientation=Orientation.Horizontal,VerticalAlignment=VerticalAlignment.Center};
        if(onAddTime!=null){var b=SB("+ Time",B("1E2235"),B("4ECCA3"));b.Click+=(_,_)=>onAddTime();btns.Children.Add(b);}
        var rb=SB(rl,B("1A1D2E"),rc);rb.Click+=(_,_)=>onRemove();btns.Children.Add(rb);
        Grid.SetColumn(btns,1);g.Children.Add(left);g.Children.Add(btns);row.Child=g;return row;
    }
    private static Button SB(string text,SolidColorBrush bg,SolidColorBrush fg) {
        var btn=new Button{Content=text,Background=bg,Foreground=fg,BorderThickness=new Thickness(0),Padding=new Thickness(10,5,10,5),Margin=new Thickness(4,0,0,0),FontFamily=new FontFamily("Segoe UI"),FontSize=11,Cursor=System.Windows.Input.Cursors.Hand};
        var t=new ControlTemplate(typeof(Button));var f=new FrameworkElementFactory(typeof(Border));
        f.SetBinding(Border.BackgroundProperty,new System.Windows.Data.Binding("Background"){RelativeSource=new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent)});
        f.SetValue(Border.CornerRadiusProperty,new CornerRadius(5));
        f.SetBinding(Border.PaddingProperty,new System.Windows.Data.Binding("Padding"){RelativeSource=new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent)});
        var p=new FrameworkElementFactory(typeof(ContentPresenter));
        p.SetValue(ContentPresenter.HorizontalAlignmentProperty,HorizontalAlignment.Center);
        p.SetValue(ContentPresenter.VerticalAlignmentProperty,VerticalAlignment.Center);
        f.AppendChild(p);t.VisualTree=f;btn.Template=t;return btn;
    }
    private static TextBlock MT(string t)=>new(){Text=t,FontFamily=new FontFamily("Segoe UI"),FontSize=12,Foreground=B("8888AA"),Margin=new Thickness(4,8,0,0)};
    private static SolidColorBrush B(string h)=>new(Color.FromRgb(Convert.ToByte(h[0..2],16),Convert.ToByte(h[2..4],16),Convert.ToByte(h[4..6],16)));
    private static string NE(string r){var s=r.Trim().ToLower();return string.IsNullOrEmpty(s)?"":s.EndsWith(".exe")?s:s+".exe";}
    private static string FE(string exe){var n=exe.Replace(".exe","",StringComparison.OrdinalIgnoreCase);return n.Length==0?exe:char.ToUpper(n[0])+n[1..];}
    private static void Err(string m)=>MessageBox.Show(m,"Screen Time",MessageBoxButton.OK,MessageBoxImage.Error);
    private static void Info(string m)=>MessageBox.Show(m,"Screen Time",MessageBoxButton.OK,MessageBoxImage.Information);
    private const string RK=@"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string RV="ScreenTimeSvc";
    private static string SvcExePath(){
        var dir=System.IO.Path.GetDirectoryName(Environment.ProcessPath??"")??AppDomain.CurrentDomain.BaseDirectory;
        return System.IO.Path.Combine(dir,"ScreenTimeSvc.exe");
    }
    private static bool InStartup(){try{using var k=Registry.CurrentUser.OpenSubKey(RK);return k?.GetValue(RV)!=null;}catch{return false;}}
    private static void SetStartup(bool on){
        try{using var k=Registry.CurrentUser.OpenSubKey(RK,true)!;
            if(on)k.SetValue(RV,$"\"{SvcExePath()}\"");
            else k.DeleteValue(RV,false);
        }catch{}
    }
    public static void EnsureServiceRunning(){
        try{
            var svcPath=SvcExePath();
            if(!System.IO.File.Exists(svcPath))return;
            var running=Process.GetProcessesByName("ScreenTimeSvc").Length>0;
            if(!running)Process.Start(new ProcessStartInfo(svcPath){UseShellExecute=true,WindowStyle=ProcessWindowStyle.Hidden});
        }catch{}
    }
    private System.Windows.Forms.NotifyIcon? _tray;
    private void SetupTray() {
        _tray = new System.Windows.Forms.NotifyIcon();
        var icoPath = System.IO.Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "icon.ico");
        _tray.Icon = System.IO.File.Exists(icoPath)
            ? new System.Drawing.Icon(icoPath)
            : System.Drawing.SystemIcons.Application;
        _tray.Text = "Screen Time";
        _tray.Visible = true;
        _tray.DoubleClick += (_,_) => { var d = new LoginWindow(); if (d.ShowDialog()==true) { Show(); Activate(); } };
        var menu = new System.Windows.Forms.ContextMenuStrip();
        menu.Items.Add("Open", null, (_,_) => { var d = new LoginWindow(); if (d.ShowDialog()==true) { Show(); Activate(); } });
        menu.Items.Add(new System.Windows.Forms.ToolStripSeparator());
        menu.Items.Add("Exit Service", null, (_,_) => {
            _tray.Visible = false;
            foreach (var p in System.Diagnostics.Process.GetProcessesByName("ScreenTimeSvc"))
                try { p.Kill(); } catch {}
            System.Windows.Application.Current.Shutdown();
        });
        _tray.ContextMenuStrip = menu;
    }
    protected override void OnClosing(System.ComponentModel.CancelEventArgs e){
        e.Cancel = true;
        _inactivityTimer.Stop();
        Hide();
    }
}
'@ | Set-Content "$PROJ\MainWindow.xaml.cs" -Encoding UTF8

# ── LoginWindow.xaml ──────────────────────────────────────────────────────────
@'
<Window x:Class="ScreenTime.LoginWindow"
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Screen Time" Width="700" Height="600"
        WindowStartupLocation="CenterScreen" ResizeMode="NoResize"
        Background="#0F1117" WindowStyle="None" AllowsTransparency="False">
  <Grid>
    <!-- Blurred background dashboard (non-interactive) -->
    <StackPanel IsHitTestVisible="False" Opacity="0.18" Margin="0">
      <Border Height="56" Background="#13162A">
        <Grid Margin="24,0">
          <TextBlock Text="&#x23F0;  Screen Time" VerticalAlignment="Center" FontFamily="Segoe UI Light" FontSize="22" Foreground="#EEEEFF"/>
        </Grid>
      </Border>
      <StackPanel Margin="40,30">
        <Border Background="#1A1D2E" CornerRadius="10" Padding="22,18" Margin="0,0,0,12">
          <StackPanel>
            <TextBlock Text="Today's Screen Time" FontFamily="Segoe UI Semibold" FontSize="13" Foreground="#EEEEFF" HorizontalAlignment="Center" Margin="0,0,0,10"/>
            <TextBlock Text="0" FontFamily="Segoe UI Light" FontSize="64" Foreground="#FF4F6D" HorizontalAlignment="Center"/>
            <TextBlock Text="minutes used" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" HorizontalAlignment="Center"/>
          </StackPanel>
        </Border>
      </StackPanel>
    </StackPanel>
    <!-- PIN overlay -->
    <Border Background="#CC0F1117" HorizontalAlignment="Stretch" VerticalAlignment="Stretch"/>
    <Border Background="#1A1D2E" CornerRadius="16" Padding="40,36"
            HorizontalAlignment="Center" VerticalAlignment="Center" MinWidth="340">
      <StackPanel>
        <TextBlock x:Name="TitleBlock" Text="&#x1F512;  Screen Time"
                   FontFamily="Segoe UI Light" FontSize="26" Foreground="White"
                   HorizontalAlignment="Center" Margin="0,0,0,6"/>
        <TextBlock x:Name="SubtitleBlock" Text="Enter your parent PIN"
                   FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA"
                   HorizontalAlignment="Center" Margin="0,0,0,24"/>
        <!-- Setup fields (hidden by default) -->
        <StackPanel x:Name="SetupPanel" Visibility="Collapsed">
          <TextBlock Text="New PIN (min 4 characters)" FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA" Margin="0,0,0,6"/>
          <PasswordBox x:Name="NewPin1Box" FontSize="18" Background="#0F1117" Foreground="White" BorderBrush="#2A2D45" Padding="10,8" Margin="0,0,0,12"/>
          <TextBlock Text="Confirm PIN" FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA" Margin="0,0,0,6"/>
          <PasswordBox x:Name="NewPin2Box" FontSize="18" Background="#0F1117" Foreground="White" BorderBrush="#2A2D45" Padding="10,8"/>
        </StackPanel>
        <!-- Login field -->
        <StackPanel x:Name="LoginPanel">
          <TextBlock Text="Parent PIN" FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA" Margin="0,0,0,6"/>
          <PasswordBox x:Name="PinBox" FontSize="18" Background="#0F1117" Foreground="White" BorderBrush="#2A2D45" Padding="10,8" KeyDown="PinBox_KeyDown"/>
        </StackPanel>
        <Button x:Name="ActionBtn" Content="Unlock" Margin="0,20,0,0"
                FontFamily="Segoe UI Semibold" FontSize="13"
                Background="#FF4F6D" Foreground="White" BorderThickness="0"
                Padding="0,14" Cursor="Hand" Click="Action_Click">
          <Button.Template><ControlTemplate TargetType="Button">
            <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate></Button.Template>
        </Button>
        <TextBlock x:Name="ErrBlock" Foreground="#FF4F6D" FontSize="11"
                   FontFamily="Segoe UI" HorizontalAlignment="Center"
                   Margin="0,10,0,0" Visibility="Collapsed"/>
      </StackPanel>
    </Border>
  </Grid>
</Window>
'@ | Set-Content "$PROJ\LoginWindow.xaml" -Encoding UTF8

@'
using System.Windows;
using System.Windows.Input;
namespace ScreenTime;
public partial class LoginWindow : Window {
    private readonly bool _isSetup;
    public LoginWindow(bool isSetup = false) {
        InitializeComponent();
        _isSetup = isSetup;
        if (isSetup) {
            TitleBlock.Text = "Welcome to Screen Time";
            SubtitleBlock.Text = "Create a parent PIN to get started";
            ActionBtn.Content = "Create PIN";
            ActionBtn.Background = System.Windows.Media.Brushes.LimeGreen;
            SetupPanel.Visibility = Visibility.Visible;
            LoginPanel.Visibility = Visibility.Collapsed;
        } else {
            Loaded += (_, _) => PinBox.Focus();
        }
    }
    private void PinBox_KeyDown(object s, KeyEventArgs e) { if (e.Key == Key.Enter) Action(); }
    private void Action_Click(object s, RoutedEventArgs e) => Action();
    private void Action() {
        if (_isSetup) {
            if (NewPin1Box.Password.Length < 4) { ShowErr("Min 4 characters."); return; }
            if (NewPin1Box.Password != NewPin2Box.Password) { ShowErr("PINs don't match."); return; }
            var cfg = Storage.LoadConfig();
            cfg.PinHash = Storage.HashPin(NewPin1Box.Password);
            Storage.SaveConfig(cfg);
            DialogResult = true;
        } else {
            if (Storage.HashPin(PinBox.Password) == Storage.LoadConfig().PinHash) {
                DialogResult = true;
            } else {
                ShowErr("Incorrect PIN."); PinBox.Clear();
            }
        }
    }
    private void ShowErr(string msg) { ErrBlock.Text = msg; ErrBlock.Visibility = Visibility.Visible; }
}
'@ | Set-Content "$PROJ\LoginWindow.xaml.cs" -Encoding UTF8

# ── SetupPinWindow.xaml ───────────────────────────────────────────────────────
@'
<Window x:Class="ScreenTime.SetupPinWindow"
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Screen Time - Setup" Width="420" SizeToContent="Height"
        WindowStartupLocation="CenterScreen" ResizeMode="NoResize"
        Background="#0F1117" WindowStyle="ToolWindow">
  <StackPanel Margin="40,36">
    <TextBlock Text="Welcome to Screen Time" FontFamily="Segoe UI Light" FontSize="22" Foreground="White" HorizontalAlignment="Center" Margin="0,0,0,8"/>
    <TextBlock Text="Create a parent PIN to get started." FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA" HorizontalAlignment="Center" Margin="0,0,0,28"/>
    <TextBlock Text="New PIN (min 4 characters)" FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA" Margin="0,0,0,6"/>
    <PasswordBox x:Name="Pin1Box" FontSize="18" Background="#1A1D2E" Foreground="White" BorderBrush="#2A2D45" Padding="10,8"/>
    <TextBlock Text="Confirm PIN" FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA" Margin="0,16,0,6"/>
    <PasswordBox x:Name="Pin2Box" FontSize="18" Background="#1A1D2E" Foreground="White" BorderBrush="#2A2D45" Padding="10,8"/>
    <Button Content="Create PIN" Margin="0,20,0,0" FontFamily="Segoe UI Semibold" FontSize="13"
            Background="#4ECCA3" Foreground="#0F1117" BorderThickness="0" Padding="0,12" Cursor="Hand" Click="Create_Click">
      <Button.Template><ControlTemplate TargetType="Button">
        <Border Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
      </ControlTemplate></Button.Template>
    </Button>
    <TextBlock x:Name="ErrBlock" Foreground="#FF4F6D" FontSize="11" FontFamily="Segoe UI" HorizontalAlignment="Center" Margin="0,10,0,0" Visibility="Collapsed"/>
  </StackPanel>
</Window>
'@ | Set-Content "$PROJ\SetupPinWindow.xaml" -Encoding UTF8

# ── SetupPinWindow.xaml.cs ────────────────────────────────────────────────────
@'
using System.Windows;
namespace ScreenTime;
public partial class SetupPinWindow : Window {
    public SetupPinWindow() { InitializeComponent(); }
    private void Create_Click(object s, RoutedEventArgs e) {
        if(Pin1Box.Password.Length<4){ErrBlock.Text="Min 4 characters.";ErrBlock.Visibility=Visibility.Visible;return;}
        if(Pin1Box.Password!=Pin2Box.Password){ErrBlock.Text="PINs don't match.";ErrBlock.Visibility=Visibility.Visible;return;}
        var cfg=Storage.LoadConfig(); cfg.PinHash=Storage.HashPin(Pin1Box.Password); Storage.SaveConfig(cfg);
        DialogResult=true;
    }
}
'@ | Set-Content "$PROJ\SetupPinWindow.xaml.cs" -Encoding UTF8

# ── PinDialog.xaml ────────────────────────────────────────────────────────────
@'
<Window x:Class="ScreenTime.PinDialog"
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Screen Time" Width="360" SizeToContent="Height"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#1A1D2E" WindowStyle="ToolWindow">
  <StackPanel Margin="28,24">
    <TextBlock x:Name="PromptBlock" FontFamily="Segoe UI" FontSize="13" Foreground="#CCCCDD" TextWrapping="Wrap" Margin="0,0,0,12"/>
    <PasswordBox x:Name="PinBox" FontSize="18" Background="#0F1117" Foreground="White" BorderBrush="#2A2D45" Padding="10,8" KeyDown="PinBox_KeyDown"/>
    <Button Content="Confirm" Margin="0,16,0,0" FontFamily="Segoe UI Semibold" FontSize="13"
            Background="#FF4F6D" Foreground="White" BorderThickness="0" Padding="0,11" Cursor="Hand" Click="Confirm_Click">
      <Button.Template><ControlTemplate TargetType="Button">
        <Border Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
      </ControlTemplate></Button.Template>
    </Button>
  </StackPanel>
</Window>
'@ | Set-Content "$PROJ\PinDialog.xaml" -Encoding UTF8

# ── PinDialog.xaml.cs ─────────────────────────────────────────────────────────
@'
using System.Windows; using System.Windows.Input;
namespace ScreenTime;
public partial class PinDialog : Window {
    public string Pin { get; private set; } = "";
    public PinDialog(string prompt) { InitializeComponent(); PromptBlock.Text=prompt; Loaded+=(_,_)=>PinBox.Focus(); }
    private void PinBox_KeyDown(object s, KeyEventArgs e) { if(e.Key==Key.Enter) Confirm(); }
    private void Confirm_Click(object s, RoutedEventArgs e) => Confirm();
    private void Confirm() { Pin=PinBox.Password; DialogResult=true; }
}
'@ | Set-Content "$PROJ\PinDialog.xaml.cs" -Encoding UTF8

# ── AddTimeDialog.xaml ────────────────────────────────────────────────────────
@'
<Window x:Class="ScreenTime.AddTimeDialog"
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Add Time" Width="340" SizeToContent="Height"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#1A1D2E" WindowStyle="ToolWindow">
  <Window.Resources>
    <Style x:Key="TBtn" TargetType="Button">
      <Setter Property="Background" Value="#6C63FF"/><Setter Property="Foreground" Value="White"/>
      <Setter Property="FontFamily" Value="Segoe UI Semibold"/><Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="0,12"/><Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <StackPanel Margin="28,24">
    <TextBlock x:Name="TitleBlock" FontFamily="Segoe UI Semibold" FontSize="15" Foreground="#EEEEFF" HorizontalAlignment="Center" Margin="0,0,0,6"/>
    <TextBlock Text="Pick how much time to add:" FontFamily="Segoe UI" FontSize="11" Foreground="#8888AA" HorizontalAlignment="Center" Margin="0,0,0,20"/>
    <UniformGrid x:Name="PickerGrid" Columns="3" Margin="0,0,0,0">
      <Button Content="15 min" Style="{StaticResource TBtn}" Click="Pick_Click" Tag="15" Margin="4"/>
      <Button Content="30 min" Style="{StaticResource TBtn}" Click="Pick_Click" Tag="30" Margin="4"/>
      <Button Content="1 hour" Style="{StaticResource TBtn}" Click="Pick_Click" Tag="60" Margin="4"/>
    </UniformGrid>
    <Border x:Name="PinPanel" Visibility="Collapsed" Margin="0,16,0,0">
      <StackPanel>
        <TextBlock x:Name="PinPrompt" FontFamily="Segoe UI" FontSize="12" Foreground="#EEEEFF" Margin="0,0,0,8" TextWrapping="Wrap"/>
        <PasswordBox x:Name="PinBox" FontSize="18" Background="#0F1117" Foreground="White" BorderBrush="#2A2D45" Padding="10,8" KeyDown="PinBox_KeyDown"/>
        <TextBlock x:Name="ErrBlock" Foreground="#FF4F6D" FontSize="11" FontFamily="Segoe UI" Margin="0,6,0,0" Visibility="Collapsed"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
          <Button Content="Back" Click="Back_Click" Margin="0,0,8,0"
                  Background="#252840" Foreground="White" BorderThickness="0" Padding="16,10"
                  FontFamily="Segoe UI Semibold" FontSize="13" Cursor="Hand">
            <Button.Template><ControlTemplate TargetType="Button">
              <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
            </ControlTemplate></Button.Template>
          </Button>
          <Button Content="Confirm" Click="Confirm_Click"
                  Background="#4ECCA3" Foreground="#0F1117" BorderThickness="0" Padding="16,10"
                  FontFamily="Segoe UI Semibold" FontSize="13" Cursor="Hand">
            <Button.Template><ControlTemplate TargetType="Button">
              <Border Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
            </ControlTemplate></Button.Template>
          </Button>
        </StackPanel>
      </StackPanel>
    </Border>
  </StackPanel>
</Window>
'@ | Set-Content "$PROJ\AddTimeDialog.xaml" -Encoding UTF8

# ── AddTimeDialog.xaml.cs ─────────────────────────────────────────────────────
@'
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
namespace ScreenTime;
public partial class AddTimeDialog : Window {
    public string Pin { get; private set; } = "";
    public int Minutes { get; private set; } = 15;
    private readonly string _appName;
    public AddTimeDialog(string appName) {
        InitializeComponent(); _appName = appName;
        TitleBlock.Text = $"Add time for {appName}";
    }
    private void Pick_Click(object s, RoutedEventArgs e) {
        if (s is Button btn && int.TryParse(btn.Tag?.ToString(), out int m)) {
            Minutes = m;
            string label = m < 60 ? $"{m} minutes" : "1 hour";
            PinPrompt.Text = $"Parent PIN to add {label} for {_appName}:";
            PickerGrid.Visibility = Visibility.Collapsed;
            PinPanel.Visibility = Visibility.Visible;
            PinBox.Focus();
        }
    }
    private void Back_Click(object s, RoutedEventArgs e) {
        PinPanel.Visibility = Visibility.Collapsed;
        PickerGrid.Visibility = Visibility.Visible;
        ErrBlock.Visibility = Visibility.Collapsed;
    }
    private void PinBox_KeyDown(object s, KeyEventArgs e) { if (e.Key == Key.Enter) Confirm(); }
    private void Confirm_Click(object s, RoutedEventArgs e) => Confirm();
    private void Confirm() { Pin = PinBox.Password; DialogResult = true; }
}
'@ | Set-Content "$PROJ\AddTimeDialog.xaml.cs" -Encoding UTF8

# ── PickProcessWindow.xaml ────────────────────────────────────────────────────
@'
<Window x:Class="ScreenTime.PickProcessWindow"
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Pick Running App" Width="360" Height="460"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#0F1117" WindowStyle="ToolWindow">
  <Grid Margin="16">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <TextBlock Grid.Row="0" Text="Select a running app:" FontFamily="Segoe UI" FontSize="12" Foreground="#8888AA" Margin="0,0,0,10"/>
    <ListBox Grid.Row="1" x:Name="ProcList" Background="#1A1D2E" Foreground="#EEEEFF" BorderBrush="#2A2D45"
             FontFamily="Segoe UI" FontSize="12" MouseDoubleClick="ProcList_DoubleClick"/>
    <Button Grid.Row="2" Content="Select" Margin="0,12,0,0" FontFamily="Segoe UI Semibold" FontSize="13"
            Background="#6C63FF" Foreground="White" BorderThickness="0" Padding="0,10" Cursor="Hand" Click="Select_Click">
      <Button.Template><ControlTemplate TargetType="Button">
        <Border Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
      </ControlTemplate></Button.Template>
    </Button>
  </Grid>
</Window>
'@ | Set-Content "$PROJ\PickProcessWindow.xaml" -Encoding UTF8

# ── PickProcessWindow.xaml.cs ─────────────────────────────────────────────────
@'
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
namespace ScreenTime;
public partial class PickProcessWindow : Window {
    public string SelectedExe { get; private set; } = "";
    public PickProcessWindow() {
        InitializeComponent();
        var skip = new[]{"idle","system","secure system","registry","smss","csrss","wininit","winlogon","services","lsass","svchost","dwm","explorer","screentime"};
        var procs = Process.GetProcesses()
            .Where(p=>!string.IsNullOrEmpty(p.MainWindowTitle)||p.ProcessName.ToLower()=="explorer")
            .Where(p=>!skip.Contains(p.ProcessName.ToLower()))
            .Select(p=>p.ProcessName.ToLower()+".exe")
            .Distinct().OrderBy(x=>x).ToList();
        foreach(var p in procs) ProcList.Items.Add(p);
    }
    private void ProcList_DoubleClick(object s, System.Windows.Input.MouseButtonEventArgs e) => Pick();
    private void Select_Click(object s, RoutedEventArgs e) => Pick();
    private void Pick() {
        if(ProcList.SelectedItem is string exe){SelectedExe=exe;DialogResult=true;}
    }
}
'@ | Set-Content "$PROJ\PickProcessWindow.xaml.cs" -Encoding UTF8

# ── ScreenTimeSvc project (sibling folder, NOT inside ScreenTime project) ─────
$SVCPROJ = Join-Path $ROOT "ScreenTimeSvc"
New-Item -ItemType Directory -Force -Path $SVCPROJ | Out-Null

@'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>WinExe</OutputType>
    <TargetFramework>net8.0-windows</TargetFramework>
    <UseWPF>true</UseWPF>
    <StartupObject>ScreenTime.Program</StartupObject>
    <Nullable>enable</Nullable>
    <RuntimeIdentifier>win-x64</RuntimeIdentifier>
    <SelfContained>true</SelfContained>
    <PublishSingleFile>true</PublishSingleFile>
    <IncludeNativeLibrariesForSelfExtract>true</IncludeNativeLibrariesForSelfExtract>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.Win32.Registry" Version="5.0.0"/>
  </ItemGroup>
</Project>
'@ | Set-Content "$SVCPROJ\ScreenTimeSvc.csproj" -Encoding UTF8

# Copy shared AppConfig.cs into the svc project (same namespace, same storage)
@'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32;

// ── Shared config/storage types (duplicated for standalone build) ─────────────
namespace ScreenTime {
public class AppConfig {
    public string PinHash { get; set; } = "9AF15B336E6A9619928537DF30B2E6A2376569FCF9D7E773ECCEDE65606529A0";
    public int DailyLimitMinutes { get; set; } = 120;
    public string AllowedStart { get; set; } = "07:00";
    public string AllowedEnd   { get; set; } = "22:00";
    public bool Enabled        { get; set; } = true;
    public int WarningMinutes  { get; set; } = 5;
    public List<string> BlockedApps { get; set; } = new();
    public Dictionary<string,int> AppLimits { get; set; } = new();
    public bool DowntimeEnabled { get; set; } = false;
    public bool DailyLimitEnabled { get; set; } = true;
    public bool WarningEnabled { get; set; } = true;
}
public class DayUsage {
    public int TotalSeconds { get; set; } = 0;
    public Dictionary<string,int> AppSeconds { get; set; } = new();
}
public static class Storage {
    private static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),"ScreenTimeApp");
    private static readonly string CfgPath  = Path.Combine(Dir,"config.json");
    private static readonly string UsagePath = Path.Combine(Dir,"usage.json");
    private static readonly string LogPath   = Path.Combine(Dir,"log.txt");
    static Storage() { Directory.CreateDirectory(Dir); }
    public static AppConfig LoadConfig() {
        if (!File.Exists(CfgPath)) return new AppConfig();
        try { return JsonSerializer.Deserialize<AppConfig>(File.ReadAllText(CfgPath)) ?? new(); } catch { return new(); }
    }
    public static void SaveConfig(AppConfig c) => File.WriteAllText(CfgPath, JsonSerializer.Serialize(c));
    public static Dictionary<string,DayUsage> LoadUsage() {
        if (!File.Exists(UsagePath)) return new();
        try { return JsonSerializer.Deserialize<Dictionary<string,DayUsage>>(File.ReadAllText(UsagePath)) ?? new(); } catch { return new(); }
    }
    public static void SaveUsage(Dictionary<string,DayUsage> u) => File.WriteAllText(UsagePath, JsonSerializer.Serialize(u));
    public static string TodayKey() => DateTime.Today.ToString("yyyy-MM-dd");
    public static DayUsage GetToday(Dictionary<string,DayUsage> u) {
        if (!u.ContainsKey(TodayKey())) u[TodayKey()] = new DayUsage();
        return u[TodayKey()];
    }
    public static void AddUsage(string exe, int seconds) {
        var u = LoadUsage(); var d = GetToday(u);
        d.TotalSeconds += seconds;
        if (!d.AppSeconds.ContainsKey(exe)) d.AppSeconds[exe] = 0;
        d.AppSeconds[exe] += seconds;
        SaveUsage(u);
    }
    public static int MinsLeftOverall(AppConfig cfg, DayUsage d) => Math.Max(0, cfg.DailyLimitMinutes - d.TotalSeconds/60);
    public static bool TimeInRange(AppConfig cfg) {
        if (!cfg.DowntimeEnabled) return true;
        var now = TimeOnly.FromDateTime(DateTime.Now);
        if (!TimeOnly.TryParseExact(cfg.AllowedStart,"HH:mm",out var start)) return true;
        if (!TimeOnly.TryParseExact(cfg.AllowedEnd,  "HH:mm",out var end))   return true;
        return start <= end ? now >= start && now <= end : now >= start || now <= end;
    }
    public static string HashPin(string pin) {
        var b = System.Security.Cryptography.SHA256.HashData(Encoding.UTF8.GetBytes(pin));
        return Convert.ToHexString(b);
    }
    public static void Log(string msg) {
        try { File.AppendAllText(LogPath, $"[{DateTime.Now:HH:mm:ss}] [SVC] {msg}\n"); } catch {}
    }
}

// ── Background enforcement service with its own WPF lock screen ──────────────
class Program {
    static readonly string AppDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ScreenTimeApp");
    static readonly Dictionary<string,DateTime> Grace = new();
    static int _tick = 0;
    static bool _lockShown = false;
    static DateTime _snoozedUntil = DateTime.MinValue;
    public static void SnoozeLock() {
        _lockShown = false;
        _snoozedUntil = DateTime.Now.AddSeconds(10);
    }
    static System.Windows.Application? _app;

    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
    struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }

    static bool IsUserActive() {
        var info = new LASTINPUTINFO { cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf<LASTINPUTINFO>() };
        GetLastInputInfo(ref info);
        return (uint)Environment.TickCount - info.dwTime < 30000;
    }

    [STAThread]
    static void Main() {
        try {
            Directory.CreateDirectory(AppDir);
            Storage.Log("Service starting...");

            var mutex = new Mutex(true, "ScreenTimeSvcMutex", out bool got);
            if (!got) { Storage.Log("Already running, exiting."); return; }

            AppDomain.CurrentDomain.UnhandledException += (s,e) => Storage.Log("CRASH: " + e.ExceptionObject);
            File.WriteAllText(Path.Combine(AppDir, "svc.pid"), Environment.ProcessId.ToString());

            Storage.Log("Creating WPF app...");
            _app = new System.Windows.Application { ShutdownMode = System.Windows.ShutdownMode.OnExplicitShutdown };

            Storage.Log("Starting enforcement thread...");
            var thread = new Thread(() => {
                while (true) {
                    Thread.Sleep(1000);
                    _tick++;
                    try { Tick(); } catch (Exception ex) { Storage.Log("Tick: " + ex.Message); }
                }
            }) { IsBackground = true };
            thread.Start();

            Storage.Log("Dispatcher running.");
            System.Windows.Threading.Dispatcher.Run();
        } catch (Exception ex) {
            try {
                File.WriteAllText(Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.Desktop),
                    "screentimesvc_crash.txt"), ex.ToString());
            } catch {}
        }
    }

    static bool InGrace(string key) {
        lock(Grace) { return Grace.TryGetValue(key, out var t) && t > DateTime.Now; }
    }
    public static void AddGrace(string key, int minutes) {
        lock(Grace) { Grace[key] = DateTime.Now.AddMinutes(minutes); }
    }
    public static void ReleaseLock() { _lockShown = false; }

    static void ShowLock(string reason, string? app, bool isBlocked) {
        if (_lockShown) return;
        _lockShown = true;
        _app!.Dispatcher.BeginInvoke(() => {
            var lw = new SvcLockWindow(reason, app, isBlocked);
            lw.Show();
        });
    }

    static readonly HashSet<string> SkipExes = new(StringComparer.OrdinalIgnoreCase) {
        "screentimesvc.exe","screentime.exe",
        "system","system idle process","registry","ntoskrnl.exe",
        "smss.exe","csrss.exe","wininit.exe","winlogon.exe","services.exe",
        "lsass.exe","lsaiso.exe","lsm.exe","svchost.exe","fontdrvhost.exe",
        "dwm.exe","conhost.exe","dllhost.exe","rundll32.exe","spoolsv.exe",
        "audiodg.exe","werfault.exe","wmiprvse.exe","winmgmt.exe",
        "taskhostw.exe","taskhost.exe","explorer.exe","sihost.exe",
        "runtimebroker.exe","startmenuexperiencehost.exe","shellexperiencehost.exe",
        "searchindexer.exe","searchhost.exe","searchprotocolhost.exe","searchfilterhost.exe",
        "dashost.exe","ctfmon.exe","logonui.exe","userinit.exe",
        "securityhealthservice.exe","msmpeng.exe","msseces.exe","sppsvc.exe","slsvc.exe",
        "wlanext.exe","wpcmon.exe","wpcumi.exe","sihclient.exe","uhssvc.exe",
        "sedlauncher.exe","msiexec.exe","wuauclt.exe","usoclient.exe",
        "tiworker.exe","trustedinstaller.exe","wbengine.exe","vssvc.exe",
        "wscntfy.exe","alg.exe","mobsync.exe","sdclt.exe","wudfhost.exe",
        "netlogon.exe","dfssvc.exe","dfsrs.exe","msdtc.exe","kdc.exe",
        "ismserv.exe","dns.exe","inetinfo.exe","regsvc.exe","rpcss.exe",
        "stisvc.exe","termsrv.exe","tlntsvr.exe","ups.exe","w32tm.exe",
        "wmiapsrv.exe","wmiadap.exe","wlidsvc.exe","cryptsvc.exe","hidserv.exe",
        "dmserver.exe","dmadmin.exe","dcomlaunch.exe","certsvc.exe","clipsrv.exe",
        "cisvc.exe","brss01a.exe","mnmsrvc.exe","rsopprov.exe","rsvp.exe",
        "scardsvr.exe","snmptrap.exe","vds.exe","netsession.exe",
        "taskmgr.exe","textinputhost.exe","windowsterminal.exe","cmd.exe",
        "powershell.exe","pwsh.exe",
    };

    static void Tick() {
        var cfg = Storage.LoadConfig();
        if (!cfg.Enabled) return;

        if (_tick % 30 == 0 && IsUserActive()) {
            try {
                var hwnd = GetForegroundWindow();
                GetWindowThreadProcessId(hwnd, out uint pid);
                var proc = Process.GetProcessById((int)pid);
                var exe = proc.ProcessName.ToLower() + ".exe";
                if (!SkipExes.Contains(exe) && !cfg.BlockedApps.Contains(exe))
                    Storage.AddUsage(exe, 30);
            } catch {}
        }

        if (_lockShown) return;

        // Blocked apps — always kill, always show lock
        foreach (var exe in cfg.BlockedApps) {
            var procs = Process.GetProcessesByName(Path.GetFileNameWithoutExtension(exe));
            if (procs.Length == 0) continue;
            foreach (var p in procs) try { p.Kill(); } catch {}
            if (DateTime.Now >= _snoozedUntil) { ShowLock($"{exe} is blocked.", exe, true); return; }
        }

        var u = Storage.LoadUsage(); var d = Storage.GetToday(u);

        // Per-app limits — only kill if NOT in grace
        foreach (var kv in cfg.AppLimits) {
            if (InGrace(kv.Key)) continue;
            int used = d.AppSeconds.TryGetValue(kv.Key, out int s) ? s/60 : 0;
            if (used >= kv.Value) {
                foreach (var p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(kv.Key)))
                    try { p.Kill(); } catch {}
                if (DateTime.Now >= _snoozedUntil) { ShowLock($"{kv.Key} limit reached ({kv.Value} min/day).", kv.Key, false); return; }
            }
        }

        if (DateTime.Now < _snoozedUntil) return;

        // Daily total — kill foreground app and show lock
        if (cfg.DailyLimitEnabled && !InGrace("_total") && Storage.MinsLeftOverall(cfg, d) <= 0) {
            try {
                var hwnd = GetForegroundWindow();
                GetWindowThreadProcessId(hwnd, out uint fpid);
                var fp = Process.GetProcessById((int)fpid);
                var fexe = fp.ProcessName.ToLower() + ".exe";
                if (!SkipExes.Contains(fexe)) fp.Kill();
            } catch {}
            ShowLock("You've used all your screen time for today.", null, false); return;
        }

        if (!Storage.TimeInRange(cfg) && !InGrace("_downtime")) {
            ShowLock($"Screen time only allowed {cfg.AllowedStart} - {cfg.AllowedEnd}.", null, false); return;
        }
    }
}

// ── Lock window shown by the service itself ───────────────────────────────────
class SvcLockWindow : System.Windows.Window {
    private readonly string? _appKey;
    private bool _allowClose = false;

    public SvcLockWindow(string reason, string? appName, bool isBlocked) {
        _appKey = appName?.ToLower();
        WindowStyle = System.Windows.WindowStyle.None;
        ResizeMode = System.Windows.ResizeMode.NoResize;
        WindowState = System.Windows.WindowState.Maximized;
        Topmost = true;
        ShowInTaskbar = false;
        Background = new System.Windows.Media.SolidColorBrush(
            System.Windows.Media.Color.FromRgb(0x0F, 0x11, 0x17));

        KeyDown += (s, e) => {
            if (e.Key == System.Windows.Input.Key.F4 &&
                System.Windows.Input.Keyboard.Modifiers == System.Windows.Input.ModifierKeys.Alt)
                e.Handled = true;
        };

        // Build UI in code (no XAML needed)
        var grid = new System.Windows.Controls.Grid();

        // Radial glow
        var glow = new System.Windows.Shapes.Ellipse {
            Width = 600, Height = 600,
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            VerticalAlignment = System.Windows.VerticalAlignment.Center,
            Fill = new System.Windows.Media.RadialGradientBrush(
                new System.Windows.Media.GradientStopCollection {
                    new(System.Windows.Media.Color.FromArgb(0x22,0xFF,0x4F,0x6D), 0),
                    new(System.Windows.Media.Colors.Transparent, 1)
                })
        };
        grid.Children.Add(glow);

        var outer = new System.Windows.Controls.StackPanel {
            VerticalAlignment = System.Windows.VerticalAlignment.Center,
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            Width = 420
        };

        // Icon
        outer.Children.Add(new System.Windows.Controls.TextBlock {
            Text = "\u23F0", FontSize = 72,
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            Foreground = Br("FF4F6D"),
            FontFamily = new System.Windows.Media.FontFamily("Segoe UI Emoji"),
            Margin = new System.Windows.Thickness(0,0,0,8)
        });

        // Heading
        outer.Children.Add(new System.Windows.Controls.TextBlock {
            Text = isBlocked ? "App Blocked" : "Time limit reached",
            FontSize = 36, FontFamily = new System.Windows.Media.FontFamily("Segoe UI Light"),
            Foreground = System.Windows.Media.Brushes.White,
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center
        });

        // Reason
        outer.Children.Add(new System.Windows.Controls.TextBlock {
            Text = reason, FontSize = 13,
            FontFamily = new System.Windows.Media.FontFamily("Segoe UI"),
            Foreground = Br("8888AA"),
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            TextAlignment = System.Windows.TextAlignment.Center,
            TextWrapping = System.Windows.TextWrapping.Wrap,
            Margin = new System.Windows.Thickness(0,10,0,32)
        });

        if (isBlocked) {
            outer.Children.Add(Card(MakeButton("Close", "FF4F6D", () => { _allowClose=true; Close(); Program.SnoozeLock(); })));
        } else {
            var picker = new System.Windows.Controls.StackPanel();
            picker.Children.Add(Lbl("Need more time?", 16, "EEEEFF", bold: true, center: true, margin: new System.Windows.Thickness(0,0,0,16)));
            picker.Children.Add(MakeButton("+ 15 Minutes", "6C63FF", () => ShowPin(picker, 15)));
            picker.Children.Add(MakeButton("+ 30 Minutes", "6C63FF", () => ShowPin(picker, 30), new(4,0,4,4)));
            picker.Children.Add(MakeButton("+ 1 Hour",     "6C63FF", () => ShowPin(picker, 60), new(4,0,4,4)));
            picker.Children.Add(MakeButton("Close",        "252840", () => { _allowClose=true; Close(); Program.SnoozeLock(); }, new(4,8,4,0)));
            outer.Children.Add(Card(picker));
        }

        grid.Children.Add(outer);
        Content = grid;
    }

    int _pendingMins = 0;

    void ShowPin(System.Windows.Controls.StackPanel picker, int mins) {
        _pendingMins = mins;
        picker.Children.Clear();
        string label = mins < 60 ? $"{mins} minutes" : "1 hour";
        picker.Children.Add(Lbl($"Parent PIN to add {label}:", 13, "EEEEFF", center: true, margin: new System.Windows.Thickness(0,0,0,12)));
        var pb = new System.Windows.Controls.PasswordBox {
            FontSize = 22, Background = Br("0F1117"),
            Foreground = System.Windows.Media.Brushes.White,
            BorderBrush = Br("2A2D45"), Padding = new(10,8,10,8)
        };
        var err = new System.Windows.Controls.TextBlock {
            Foreground = Br("FF4F6D"), FontSize = 11,
            FontFamily = new("Segoe UI"),
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            Margin = new System.Windows.Thickness(0,8,0,0),
            Visibility = System.Windows.Visibility.Collapsed
        };
        pb.KeyDown += (s,e) => { if (e.Key == System.Windows.Input.Key.Enter) TryConfirm(pb, err); };
        picker.Children.Add(pb);
        picker.Children.Add(err);
        picker.Children.Add(MakeButton("Confirm", "4ECCA3", () => TryConfirm(pb, err), new System.Windows.Thickness(0,12,0,0), fg: "0F1117"));
        picker.Children.Add(MakeButton("Back", "252840", () => {
            picker.Children.Clear();
            picker.Children.Add(Lbl("Need more time?", 16, "EEEEFF", bold: true, center: true, margin: new System.Windows.Thickness(0,0,0,16)));
            picker.Children.Add(MakeButton("+ 15 Minutes", "6C63FF", () => ShowPin(picker, 15)));
            picker.Children.Add(MakeButton("+ 30 Minutes", "6C63FF", () => ShowPin(picker, 30), new(4,0,4,4)));
            picker.Children.Add(MakeButton("+ 1 Hour",     "6C63FF", () => ShowPin(picker, 60), new(4,0,4,4)));
        }, new System.Windows.Thickness(0,6,0,0)));
        pb.Focus();
    }

    void TryConfirm(System.Windows.Controls.PasswordBox pb, System.Windows.Controls.TextBlock err) {
        if (Storage.HashPin(pb.Password) != Storage.LoadConfig().PinHash) {
            err.Text = "Incorrect PIN."; err.Visibility = System.Windows.Visibility.Visible; pb.Clear(); return;
        }
        Program.AddGrace("_total", _pendingMins);
        Program.AddGrace("_downtime", _pendingMins);
        if (_appKey != null) Program.AddGrace(_appKey, _pendingMins);
        Program.ReleaseLock();
        _allowClose = true; Close();
    }

    protected override void OnClosing(System.ComponentModel.CancelEventArgs e) {
        if (!_allowClose) e.Cancel = true;
    }

    static System.Windows.Controls.Border Card(System.Windows.UIElement content) =>
        new() {
            Background = Br("1A1D2E"),
            CornerRadius = new System.Windows.CornerRadius(14), Padding = new System.Windows.Thickness(32,28,32,28),
            Child = content
        };

    static System.Windows.Controls.Button MakeButton(string text, string color, Action click,
        System.Windows.Thickness? margin = null, string fg = "FFFFFF") {
        var btn = new System.Windows.Controls.Button {
            Content = text, Background = Br(color),
            Foreground = Br(fg), BorderThickness = new(0),
            Padding = new System.Windows.Thickness(0,16,0,16), Cursor = System.Windows.Input.Cursors.Hand,
            FontFamily = new("Segoe UI Semibold"), FontSize = 14,
            Margin = margin ?? new(4)
        };
        var tpl = new System.Windows.Controls.ControlTemplate(typeof(System.Windows.Controls.Button));
        var factory = new System.Windows.FrameworkElementFactory(typeof(System.Windows.Controls.Border));
        factory.SetBinding(System.Windows.Controls.Border.BackgroundProperty,
            new System.Windows.Data.Binding("Background") {
                RelativeSource = new(System.Windows.Data.RelativeSourceMode.TemplatedParent)
            });
        factory.SetValue(System.Windows.Controls.Border.CornerRadiusProperty, new System.Windows.CornerRadius(10));
        factory.SetBinding(System.Windows.Controls.Border.PaddingProperty,
            new System.Windows.Data.Binding("Padding") {
                RelativeSource = new(System.Windows.Data.RelativeSourceMode.TemplatedParent)
            });
        var cp = new System.Windows.FrameworkElementFactory(typeof(System.Windows.Controls.ContentPresenter));
        cp.SetValue(System.Windows.Controls.ContentPresenter.HorizontalAlignmentProperty, System.Windows.HorizontalAlignment.Center);
        cp.SetValue(System.Windows.Controls.ContentPresenter.VerticalAlignmentProperty, System.Windows.VerticalAlignment.Center);
        factory.AppendChild(cp); tpl.VisualTree = factory; btn.Template = tpl;
        btn.Click += (_,_) => click();
        return btn;
    }

    static System.Windows.Controls.TextBlock Lbl(string text, double size, string color,
        bool bold = false, bool center = false, System.Windows.Thickness? margin = null) =>
        new() {
            Text = text, FontSize = size,
            FontFamily = new(bold ? "Segoe UI Semibold" : "Segoe UI"),
            Foreground = Br(color),
            HorizontalAlignment = center ? System.Windows.HorizontalAlignment.Center : System.Windows.HorizontalAlignment.Left,
            TextAlignment = center ? System.Windows.TextAlignment.Center : System.Windows.TextAlignment.Left,
            Margin = margin ?? new(0)
        };

    static System.Windows.Media.SolidColorBrush Br(string h) =>
        new(System.Windows.Media.Color.FromRgb(
            Convert.ToByte(h[0..2], 16),
            Convert.ToByte(h[2..4], 16),
            Convert.ToByte(h[4..6], 16)));
}
}
'@ | Set-Content "$SVCPROJ\Program.cs" -Encoding UTF8

# ── Step 2b: Download and convert icon ───────────────────────────────────────
Write-Host "  [2b/3] Downloading icon..." -ForegroundColor Yellow
$iconPng = Join-Path $DIST "icon.png"
$iconIco = Join-Path $PROJ "icon.ico"
try {
    Invoke-WebRequest -Uri "https://i.imgur.com/4gDPX3N.png" -OutFile $iconPng -UseBasicParsing
    Add-Type -AssemblyName System.Drawing
    $srcImg = [System.Drawing.Image]::FromFile($iconPng)
    $sizes = @(256, 48, 32, 16)
    $images = @{}
    foreach ($sz in $sizes) {
        $bmp = New-Object System.Drawing.Bitmap($sz, $sz)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($srcImg, 0, 0, $sz, $sz)
        $g.Dispose()
        $imgMs = New-Object System.IO.MemoryStream
        $bmp.Save($imgMs, [System.Drawing.Imaging.ImageFormat]::Png)
        $images[$sz] = $imgMs.ToArray()
        $bmp.Dispose()
    }
    $srcImg.Dispose()
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    foreach ($sz in $sizes) {
        $data = $images[$sz]
        $bw.Write([byte]$(if ($sz -eq 256) { 0 } else { $sz }))
        $bw.Write([byte]$(if ($sz -eq 256) { 0 } else { $sz }))
        $bw.Write([byte]0); $bw.Write([byte]0)
        $bw.Write([uint16]1); $bw.Write([uint16]32)
        $bw.Write([uint32]$data.Length); $bw.Write([uint32]$offset)
        $offset += $data.Length
    }
    foreach ($sz in $sizes) { $bw.Write($images[$sz]) }
    $bw.Flush()
    [System.IO.File]::WriteAllBytes($iconIco, $ms.ToArray())
    Write-Host "  Icon ready." -ForegroundColor Green
} catch {
    Write-Host "  [WARN] Icon download failed, building without icon." -ForegroundColor Yellow
    $iconIco = $null
}

# ── Step 3: Build ─────────────────────────────────────────────────────────────
Write-Host "  [3/3] Building ScreenTime.exe..." -ForegroundColor Yellow
Set-Location (Join-Path $ROOT "ScreenTime")

$env:DOTNET_ROOT = Split-Path $dotnet
$env:PATH = "$env:DOTNET_ROOT;$env:PATH"

& $dotnet publish "$PROJ\ScreenTime.csproj" -c Release -r win-x64 --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -o $DIST

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "  [ERROR] GUI build failed. See output above." -ForegroundColor Red
    Read-Host "Press Enter to exit"; exit 1
}

Write-Host "  [3b/3] Building ScreenTimeSvc.exe..." -ForegroundColor Yellow

& $dotnet publish "$SVCPROJ\ScreenTimeSvc.csproj" -c Release -r win-x64 --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -o $DIST

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "  [ERROR] Service build failed. See output above." -ForegroundColor Red
    Read-Host "Press Enter to exit"; exit 1
}

# Reset config so default PIN 0000 is always fresh on reinstall
$cfgPath = Join-Path $env:APPDATA "ScreenTimeApp\config.json"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }

# Create shortcut in root folder pointing to dist
$exeDst = Join-Path $DIST "ScreenTime.exe"
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut((Join-Path $ROOT "Screen Time.lnk"))
$shortcut.TargetPath = $exeDst
$shortcut.WorkingDirectory = $DIST
$shortcut.Description = "Screen Time Parental Controls"
if ($iconIco -and (Test-Path $iconIco)) { $shortcut.IconLocation = "$iconIco,0" }
$shortcut.Save()

Write-Host ""
Write-Host "  ============================================" -ForegroundColor Green
Write-Host "   Done!  Launching ScreenTime.exe..." -ForegroundColor Green
Write-Host "  ============================================" -ForegroundColor Green
Write-Host ""

$svcDst = Join-Path $DIST "ScreenTimeSvc.exe"
if ($iconIco -and (Test-Path $iconIco)) { Copy-Item $iconIco $DIST -Force }

# Always register service in startup registry (enforcement must always run)
$svcStartupKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
Set-ItemProperty -Path $svcStartupKey -Name "ScreenTimeSvc" -Value "`"$svcDst`"" -Force

Start-Process $svcDst -WindowStyle Hidden
Start-Process $exeDst
