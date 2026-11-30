param(
    [switch]$RequireLua52
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Push-Location $root

try {
    Write-Host "Validating JSON..."
    $jsonFiles = Get-ChildItem -Path . -Recurse -File -Filter *.json | Where-Object {
        $_.FullName -notmatch "[\\/]\.tts[\\/]bundled[\\/]"
    }
    foreach ($file in $jsonFiles) {
        try {
            Get-Content -Raw -LiteralPath $file.FullName | ConvertFrom-Json | Out-Null
        }
        catch {
            throw "Invalid JSON: $($file.FullName)`n$($_.Exception.Message)"
        }
    }

    Write-Host "Validating TTS XML fragments..."
    $xmlFiles = @(Get-ChildItem -Path ".tts/objects" -File -Filter *.xml) + @(Get-ChildItem -Path "src/UI" -File -Filter *.xml -ErrorAction SilentlyContinue)
    foreach ($file in $xmlFiles) {
        $content = Get-Content -Raw -LiteralPath $file.FullName
        if (-not [string]::IsNullOrWhiteSpace($content)) {
            try {
                [xml]("<TTSRoot>`n" + $content + "`n</TTSRoot>") | Out-Null
            }
            catch {
                throw "Invalid XML fragment: $($file.FullName)`n$($_.Exception.Message)"
            }
            foreach ($include in [regex]::Matches($content, '<Include\s+src="([^"]+)"')) {
                if (-not (Test-Path -LiteralPath (Join-Path "src" $include.Groups[1].Value))) {
                    throw "Unresolved XML Include '$($include.Groups[1].Value)' in $($file.FullName)"
                }
            }
        }
    }

    Write-Host "Checking Global XML IDs across included fragments..."
    $globalXmlIds = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    function Visit-GlobalXml([string]$path) {
        $xmlContent = Get-Content -Raw -LiteralPath $path
        $fragment = [xml]("<TTSRoot>`n" + $xmlContent + "`n</TTSRoot>")
        foreach ($node in $fragment.SelectNodes("//*[@id]")) {
            $id = $node.GetAttribute("id")
            if ($globalXmlIds.ContainsKey($id)) {
                throw "Duplicate Global XML ID '$id' in $path (first found in $($globalXmlIds[$id]))"
            }
            $globalXmlIds.Add($id, $path)
        }
        foreach ($include in $fragment.SelectNodes("//Include[@src]")) {
            Visit-GlobalXml (Join-Path "src" $include.GetAttribute("src"))
        }
    }
    Visit-GlobalXml ".tts/objects/Global.xml"

    Write-Host "Checking source module dependencies and reachability..."
    $sourceLuaFiles = @(Get-ChildItem -Path "src" -Recurse -File -Filter *.lua)
    $modules = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($file in $sourceLuaFiles) {
        $relative = $file.FullName.Substring((Join-Path $root "src").Length + 1)
        $module = ($relative -replace '\.lua$', '') -replace '[\\/]', '.'
        $modules.Add($module, $file.FullName)
    }
    $activeModules = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $visitedModules = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    function Visit-Module([string]$module, [string]$caller) {
        if (-not $modules.ContainsKey($module)) {
            throw "Unresolved require('$module') in $caller"
        }
        if ($activeModules.Contains($module)) {
            throw "Circular require('$module') in $caller"
        }
        if ($visitedModules.Contains($module)) { return }
        [void]$activeModules.Add($module)
        $source = Get-Content -Raw -LiteralPath $modules[$module]
        foreach ($dependency in [regex]::Matches($source, '(?m)^[ \t]*(?!--)[^\r\n]*?\brequire\s*\(\s*["'']([^"'']+)["'']\s*\)')) {
            Visit-Module $dependency.Groups[1].Value $modules[$module]
        }
        [void]$activeModules.Remove($module)
        [void]$visitedModules.Add($module)
    }
    $entry = Get-Content -Raw -LiteralPath ".tts/objects/Global.lua"
    $requires = [regex]::Matches($entry, '(?m)^[ \t]*require\s*\(\s*["'']([^"'']+)["'']\s*\)')
    if ($requires.Count -eq 0) {
        throw "No require() statements found in .tts/objects/Global.lua"
    }
    foreach ($match in $requires) {
        Visit-Module $match.Groups[1].Value ".tts/objects/Global.lua"
    }
    $unreachable = @($modules.Keys | Where-Object { -not $visitedModules.Contains($_) } | Sort-Object)
    if ($unreachable.Count -gt 0) {
        throw "Source modules unreachable from Global.lua: $($unreachable -join ', ')"
    }
    Write-Host "Verified $($visitedModules.Count) reachable source modules."

    Write-Host "Checking duplicate global function definitions..."
    $functionOwners = @{}
    foreach ($file in $sourceLuaFiles) {
        $content = Get-Content -Raw -LiteralPath $file.FullName
        # Lua treats "local" followed by line breaks and "function" as a local-function declaration.
        # Normalize that form before scanning so it is not mistaken for a global.
        $scanContent = [regex]::Replace($content, '(?m)^[ \t]*local[ \t]*(?:\r?\n[ \t]*)+function[ \t]+', 'local function ')
        $functionMatches = [regex]::Matches($scanContent, '(?m)^[ \t]*(local[ \t]+)?function[ \t]+([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(')
        foreach ($match in $functionMatches) {
            if ($match.Groups[1].Success) { continue }
            $name = $match.Groups[2].Value
            $relative = $file.FullName.Substring($root.Length + 1)
            if (-not $functionOwners.ContainsKey($name)) { $functionOwners[$name] = @() }
            $line = 1 + [regex]::Matches($scanContent.Substring(0, $match.Index), "`n").Count
            $functionOwners[$name] += "${relative}:$line"
        }
    }
    $duplicateGlobals = @($functionOwners.GetEnumerator() | Where-Object { $_.Value.Count -gt 1 } | Sort-Object Name)
    if ($duplicateGlobals.Count -gt 0) {
        $details = ($duplicateGlobals | ForEach-Object { "$($_.Key): $($_.Value -join ', ')" }) -join "`n"
        throw "Duplicate global function definitions found within or across source modules:`n$details"
    }

    Write-Host "Checking repeated module forward declarations..."
    $forwardDeclarationIssues = @()
    foreach ($file in $sourceLuaFiles) {
        $seen = @{}
        $lines = @(Get-Content -LiteralPath $file.FullName)
        for ($i = 0; $i -lt $lines.Count; $i++) {
            # Only unindented, uninitialised module forwards (local a, b).
            # Exclude function locals, initialisers, and nested local declarations.
            $declaration = [regex]::Match($lines[$i], '^local[ \t]+(?<names>[A-Za-z_][A-Za-z0-9_]*(?:[ \t]*,[ \t]*[A-Za-z_][A-Za-z0-9_]*)*)[ \t]*(?:--.*)?$')
            if (-not $declaration.Success) { continue }
            foreach ($name in ($declaration.Groups['names'].Value -split '[ \t]*,[ \t]*')) {
                if ($seen.ContainsKey($name)) {
                    $relative = $file.FullName.Substring($root.Length + 1)
                    $forwardDeclarationIssues += "${relative}:$($i + 1) repeats forward declaration '$name' from line $($seen[$name])."
                }
                else {
                    $seen[$name] = $i + 1
                }
            }
        }
    }
    if ($forwardDeclarationIssues.Count -gt 0) {
        throw "Repeated module forward declarations found:`n$($forwardDeclarationIssues -join "`n")"
    }

    Write-Host "Checking risky local state/context shadowing..."
    $shadowingIssues = @()
    foreach ($file in $sourceLuaFiles) {
        $lines = @(Get-Content -LiteralPath $file.FullName)
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $declaration = [regex]::Match($lines[$i], '^(?<indent>[ \t]*)local[ \t]+(?<name>state|context)[ \t]*=[ \t]*\{')
            if (-not $declaration.Success) { continue }

            $indent = $declaration.Groups['indent'].Value
            $name = $declaration.Groups['name'].Value
            $keys = @{}
            $keyIndent = $null
            $tableEnd = -1
            for ($j = $i + 1; $j -lt [Math]::Min($lines.Count, $i + 80); $j++) {
                if ([regex]::IsMatch($lines[$j], '^' + [regex]::Escape($indent) + '\}[,;]?[ \t]*$')) {
                    $tableEnd = $j
                    break
                }
                $keyMatch = [regex]::Match($lines[$j], '^(?<ws>[ \t]+)(?<key>[A-Za-z_][A-Za-z0-9_]*)[ \t]*=')
                if ($keyMatch.Success) {
                    if ($null -eq $keyIndent) { $keyIndent = $keyMatch.Groups['ws'].Value }
                    if ($keyMatch.Groups['ws'].Value -eq $keyIndent) {
                        $keys[$keyMatch.Groups['key'].Value] = $true
                    }
                }
            }
            if ($tableEnd -lt 0 -or $keys.Count -eq 0) { continue }

            $loopPattern = 'for[ \t]+[^,\r\n]+,[ \t]*' + [regex]::Escape($name) + '[ \t]+in[ \t]+pairs\('
            $memberPattern = '\b' + [regex]::Escape($name) + '\.(?<member>[A-Za-z_][A-Za-z0-9_]*)'
            for ($j = $tableEnd + 1; $j -lt $lines.Count; $j++) {
                if ($lines[$j] -match '^(?:local[ \t]+)?function[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*\(') { break }
                if (-not [regex]::IsMatch($lines[$j], $loopPattern)) { continue }

                for ($k = $j + 1; $k -lt [Math]::Min($lines.Count, $j + 40); $k++) {
                    $memberMatch = [regex]::Match($lines[$k], $memberPattern)
                    if ($memberMatch.Success -and $keys.ContainsKey($memberMatch.Groups['member'].Value)) {
                        $relative = $file.FullName.Substring($root.Length + 1)
                        $shadowingIssues += "${relative}:$($j + 1) loop variable '$name' shadows an outer table and later reads '$name.$($memberMatch.Groups['member'].Value)'."
                        break
                    }
                }
            }
        }
    }
    if ($shadowingIssues.Count -gt 0) {
        throw "Risky local state/context shadowing found:`n$($shadowingIssues -join "`n")"
    }

    Write-Host "Checking TTS test mock signatures..."
    # Test mocks are visible to Lua Diagnostics along with src/. Under-specified methods
    # can make legitimate TTS calls appear to pass redundant parameters.
    $mockRequiredArity = @{
        takeObject = 1
        setPositionSmooth = 3
        setRotationSmooth = 3
        setAttribute = 3
        setGMNotes = 1
        storeRewindState = 2
    }
    $mockPatterns = @(
        '(?<method>takeObject|setPositionSmooth|setRotationSmooth|setAttribute|setGMNotes|storeRewindState)[ \t]*=[ \t]*function[ \t]*\((?<params>[^)]*)\)',
        '\bfunction[ \t]+[A-Za-z_][A-Za-z0-9_.]*\.(?<method>takeObject|setPositionSmooth|setRotationSmooth|setAttribute|setGMNotes|storeRewindState)[ \t]*\((?<params>[^)]*)\)'
    )
    $mockSignatureIssues = @()
    foreach ($file in (Get-ChildItem -Path "tools" -File -Filter "test-*.lua")) {
        $content = Get-Content -Raw -LiteralPath $file.FullName
        foreach ($pattern in $mockPatterns) {
            foreach ($match in [regex]::Matches($content, $pattern)) {
                $method = $match.Groups["method"].Value
                $params = $match.Groups["params"].Value.Trim()
                if ($params -match '\.\.\.') { continue }
                $arity = if ([string]::IsNullOrWhiteSpace($params)) { 0 } else { $params.Split(',').Length }
                if ($arity -lt $mockRequiredArity[$method]) {
                    $line = [regex]::Matches($content.Substring(0, $match.Index), "`n").Count + 1
                    $relative = $file.FullName.Substring($root.Length + 1)
                    $mockSignatureIssues += "${relative}:${line} TTS mock '$method' accepts $arity arguments; expected $($mockRequiredArity[$method])."
                }
            }
        }
    }
    if ($mockSignatureIssues.Count -gt 0) {
        throw "Incorrect TTS mock signatures in tools/test-*.lua:`n$($mockSignatureIssues -join "`n")"
    }

    Write-Host "Checking Lua 5.2 syntax..."
    $compiler = Get-Command "luac5.2" -ErrorAction SilentlyContinue
    if ($null -eq $compiler) {
        $compiler = Get-Command "luac52" -ErrorAction SilentlyContinue
    }
    if ($null -eq $compiler) {
        if ($RequireLua52) {
            throw "Lua 5.2 compiler not found (expected luac5.2 or luac52)."
        }
        Write-Warning "Lua 5.2 compiler not found locally; skipping Lua parse. GitHub CI requires and runs this check."
    }
    else {
        $luaFiles = @(
            Get-ChildItem -Path "src" -Recurse -File -Filter *.lua
            Get-ChildItem -Path ".tts/objects" -File -Filter *.lua
        )
        # Lua 5.2 accepts multiple input files. Batch process launches, not Lua
        # chunks: each input is still parsed independently by the compiler.
        # A bounded batch also keeps command lines short on Windows.
        function Invoke-LuaParseBatches(
            [string[]]$paths,
            [string]$failureLabel,
            [hashtable]$sourcePaths = @{}
        ) {
            $batchSize = 16
            for ($offset = 0; $offset -lt $paths.Count; $offset += $batchSize) {
                $last = [Math]::Min($offset + $batchSize - 1, $paths.Count - 1)
                $batch = @($paths[$offset..$last])
                & $compiler.Source -p @batch
                if ($LASTEXITCODE -eq 0) { continue }

                # Preserve the original source path in error messages, especially
                # when the failed input is a temporary bundled-module wrapper.
                foreach ($path in $batch) {
                    & $compiler.Source -p $path
                    if ($LASTEXITCODE -ne 0) {
                        $displayPath = $path
                        if ($sourcePaths.ContainsKey($path)) {
                            $displayPath = $sourcePaths[$path]
                        }
                        throw "${failureLabel}: $displayPath"
                    }
                }
                throw "${failureLabel}: compiler rejected a batch of individually valid inputs."
            }
        }
        Invoke-LuaParseBatches -paths @($luaFiles | ForEach-Object { $_.FullName }) -failureLabel "Lua 5.2 parse failed"

        # Check the exact generated script TTS loads, not only individual source
        # modules or approximations of their luabundle wrappers.
        $generatedGlobal = Join-Path ".tts/bundled" "Global.lua"
        if (-not (Test-Path -LiteralPath $generatedGlobal -PathType Leaf)) {
            throw "Missing generated TTS script: $generatedGlobal"
        }
        Write-Host "Checking generated TTS Global.lua with Lua 5.2..."
        & $compiler.Source -p $generatedGlobal
        if ($LASTEXITCODE -ne 0) {
            throw "Lua 5.2 generated bundle parse/local-limit failed: $generatedGlobal"
        }

        # luabundle wraps each source module in a function with four parameters.
        # A module can compile by itself but exceed Lua's 200-local limit in the bundle.
        Write-Host "Checking Lua 5.2 bundled-module local limits..."
        $bundleCheckDir = Join-Path ([System.IO.Path]::GetTempPath()) ("mage-knight-lua-" + [guid]::NewGuid().ToString("N"))
        [void][System.IO.Directory]::CreateDirectory($bundleCheckDir)
        try {
            $bundleCheckFiles = [System.Collections.Generic.List[string]]::new()
            $bundleSourcePaths = @{}
            $utf8 = [System.Text.UTF8Encoding]::new($false)
            foreach ($file in $sourceLuaFiles) {
                $source = [System.IO.File]::ReadAllText($file.FullName)
                $wrapped = "return function(require, _LOADED, __bundle_register, __bundle_modules)`n" + $source + "`nend`n"
                $bundleCheckFile = Join-Path $bundleCheckDir ("module-" + $bundleCheckFiles.Count + ".lua")
                [System.IO.File]::WriteAllText($bundleCheckFile, $wrapped, $utf8)
                $bundleCheckFiles.Add($bundleCheckFile)
                $bundleSourcePaths[$bundleCheckFile] = $file.FullName
            }
            Invoke-LuaParseBatches -paths $bundleCheckFiles.ToArray() -failureLabel "Lua 5.2 bundled-module parse/local-limit failed" -sourcePaths $bundleSourcePaths
        }
        finally {
            Remove-Item -LiteralPath $bundleCheckDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Host "Checking working-tree whitespace..."
    & git diff --check
    if ($LASTEXITCODE -ne 0) { throw "git diff --check failed" }
    & git diff --cached --check
    if ($LASTEXITCODE -ne 0) { throw "git diff --cached --check failed" }

    Write-Host "Project validation passed."
}
finally {
    Pop-Location
}
