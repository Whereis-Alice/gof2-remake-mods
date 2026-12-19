# Pass a MoonSharp 3 interpreter DLL. No game assembly is loaded.
param([Parameter(Mandatory=$true)][string] $Interpreter)
$ErrorActionPreference='Stop'
[void][System.Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $Interpreter).Path)
$engine=[MoonSharp.Interpreter.Script]::new([MoonSharp.Interpreter.CoreModules]::Preset_SoftSandbox -bor [MoonSharp.Interpreter.CoreModules]::LoadMethods)
$root=Split-Path -Parent $PSScriptRoot
foreach($path in Get-ChildItem -LiteralPath "$root/scripts" -File -Recurse -Filter '*.lua') { [void]$engine.LoadString([IO.File]::ReadAllText($path.FullName),$null,$path.Name) }
[void]$engine.DoString('modules={} package={loaded=modules,preload={}} function require(name) if not modules[name] then modules[name]=package.preload[name]() end return modules[name] end')
foreach($file in ('geometry','balance','adapter','native','runtime','guidance','feedback','recovery','ram_equipment','equipment_fixture')) {
    if ($file -eq 'equipment_fixture') {$path="$root/tests/$file.lua";$key="tests.$file"} else {$path="$root/scripts/lib/$file.lua";$key="lib.$file"}
    $luaText = "modules['$key']=(function()`n"+[IO.File]::ReadAllText($path)+"`nend)()"
    [void]$engine.DoString($luaText,$null,"lib.$file")
}
$engine.Globals.Set('mainSource',[MoonSharp.Interpreter.DynValue]::NewString([IO.File]::ReadAllText("$root/scripts/main.lua")))
foreach($name in ('balance','geometry','adapter','native','runtime','guidance','equipment','recovery','feedback','flight')) {
    $lib=if($name -in @('equipment','flight')){'ram_equipment'} else {$name}
    $luaText = "local run=(function()`n"+[IO.File]::ReadAllText("$root/tests/"+$name+"_spec.lua")+"`nend)() local r=run if type(r)=='function' then r=run(require('lib.$lib')) end if type(r)=='table' then return r.checks else return r end"
    if ($name -eq 'runtime') { $luaText=$luaText.Replace("run(require('lib.runtime'))","run(require('lib.runtime'),require('lib.geometry'),require('lib.balance'),mainSource)") }
    try {
        $r=$engine.DoString($luaText,$null,$name)
        if ($r.Number -le 0) { throw "Suite returned no assertions: $name" }
        Write-Output ("MoonSharp "+$name+" = "+$r.Number)
    } catch {
        Write-Output $_.Exception.InnerException.DecoratedMessage
        throw
    }
}

# game.call in ModScriptsMore.cs receives CallbackArguments.GetArray(2).
# A Lua stand-in misses the extra nil that an empty vararg list can forward
# to a CLR method. Probe our production adapter and the actual device stop.
$invocations=[System.Collections.Generic.List[string]]::new()
$engine.Globals.Set('clrProbe',[MoonSharp.Interpreter.DynValue]::NewCallback({
    param($ctx,$a)
    $method=$a[1].String
    $num=$a.GetArray(2).Length
    $invocations.Add("$method=$num")
    if ($method -eq 'Velocity') { return $a[0] }
    return [MoonSharp.Interpreter.DynValue]::Nil
}))
$probe=@'
local game={call=clrProbe,type=function() return {} end,field=function() return nil end}
local A=require('lib.native').attach(require('lib.adapter').new(game),game)
local collision={x=360,y=-30,z=41}
local velocity,valid=A.nativePlayerVelocity(collision)
assert(valid and velocity.x==360 and velocity.z==41,'velocity returned by CLR callback')
A.sync()
A.pushFeedback({kind="player",collision=collision})
A.call0("GoF2Remake.Flight.CombatAssets","Load")
A.call(collision,"One",true)
local fixture=require('tests.equipment_fixture')(require('lib.ram_equipment'),assert)
local f=fixture()
f.begin()
f.charge()
f.game.call=clrProbe
f.listener(f.target,360,40,60,2)
assert(f.e.state==nil and f.ship.DriveMs==0 and #f.warnings==0,'device release with CLR Cancel')
'@
[void]$engine.DoString($probe,$null,'CLR call arity')
$actual=$invocations -join ','
$expected='Velocity=0,SyncTransforms=0,Hit=0,Load=0,One=1,Cancel=0,SetThrottle=1'
if ($actual -ne $expected) { throw "Unexpected game.call arguments: $actual" }
Write-Output ("MoonSharp CLR: "+$actual)
