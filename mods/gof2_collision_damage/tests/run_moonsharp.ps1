# Pass a MoonSharp 3 interpreter DLL. No game assembly is loaded.
param([Parameter(Mandatory=$true)][string] $Interpreter)
$ErrorActionPreference='Stop'
[void][System.Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $Interpreter).Path)
$engine=[MoonSharp.Interpreter.Script]::new([MoonSharp.Interpreter.CoreModules]::Preset_SoftSandbox -bor [MoonSharp.Interpreter.CoreModules]::LoadMethods)
$root=Split-Path -Parent $PSScriptRoot
foreach($path in Get-ChildItem -LiteralPath "$root/scripts" -File -Recurse -Filter '*.lua') { [void]$engine.LoadString([IO.File]::ReadAllText($path.FullName),$null,$path.Name) }
[void]$engine.DoString('modules={} package={loaded=modules,preload={}} function require(name) if not modules[name] then modules[name]=package.preload[name]() end return modules[name] end')
foreach($file in ('geometry','balance','adapter','native','runtime','guidance','feedback','ram_equipment','equipment_fixture')) {
    if ($file -eq 'equipment_fixture') {$path="$root/tests/$file.lua";$key="tests.$file"} else {$path="$root/scripts/lib/$file.lua";$key="lib.$file"}
    $luaText = "modules['$key']=(function()`n"+[IO.File]::ReadAllText($path)+"`nend)()"
    [void]$engine.DoString($luaText,$null,"lib.$file")
}
$engine.Globals.Set('mainSource',[MoonSharp.Interpreter.DynValue]::NewString([IO.File]::ReadAllText("$root/scripts/main.lua")))
foreach($name in ('balance','geometry','adapter','native','runtime','guidance','equipment','feedback','flight')) {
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
