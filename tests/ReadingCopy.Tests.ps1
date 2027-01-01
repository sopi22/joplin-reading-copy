BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\ReadingCopy.psm1') -Force
    $fixture = Get-Content (Join-Path $PSScriptRoot 'fixtures\sample-notebook.json') -Raw | ConvertFrom-Json
    $rootId = 'f0000000000000000000000000000001'
    $privateId = 'a0000000000000000000000000000005'
}

Describe 'ConvertTo-SafeName' {
    It 'removes characters Windows does not allow' {
        ConvertTo-SafeName 'Week 1: a/b\c?*"<>|' | Should -Be 'Week 1 a b c'
    }
    It 'gives a name to empty titles' {
        ConvertTo-SafeName '' | Should -Be 'Untitled'
        ConvertTo-SafeName $null | Should -Be 'Untitled'
        ConvertTo-SafeName '...' | Should -Be 'Untitled'
    }
    It 'avoids names Windows reserves' {
        ConvertTo-SafeName 'CON' | Should -Be '_CON'
    }
    It 'shortens very long titles' {
        (ConvertTo-SafeName ('x' * 200)).Length | Should -Be 80
    }
}

Describe 'New-ExportPlan' {
    BeforeAll { $plan = New-ExportPlan -Folders $fixture.folders -Notes $fixture.notes -RootId $rootId }

    It 'includes only notes inside the shared notebook' {
        $plan.Count | Should -Be 4
        $plan.Id | Should -Not -Contain $privateId
    }
    It 'keeps sub-notebooks as folders' {
        ($plan | Where-Object Title -eq 'Chicken soup?').Folder | Should -Be (Join-Path 'Recipes Mum Gran' 'Soups')
        ($plan | Where-Object Title -eq 'Adobo').Folder | Should -Be 'Recipes Mum Gran'
    }
    It 'gives two notes with the same title different file names' {
        $names = ($plan | Where-Object Title -eq 'Welcome').BaseName | Sort-Object
        $names | Should -Be @('Welcome', 'Welcome (2)')
    }
    It 'returns nothing for an empty notebook' {
        $empty = New-ExportPlan -Folders $fixture.folders -Notes @() -RootId $rootId
        @($empty).Count | Should -Be 0
    }
}

Describe 'Convert-JoplinLinks' {
    BeforeAll {
        $pic = 'b0000000000000000000000000000001'
        $targets = @{ 'a0000000000000000000000000000004' = @{ Title = 'Adobo'; Path = 'Recipes Mum Gran\Adobo.pdf' } }
        $res = @{ $pic = '_attachments/b0000000 photo.png' }
    }
    It 'points pictures at the copied file' {
        $md = Convert-JoplinLinks -Markdown "![photo](:/$pic)" -ResourcePaths $res
        $md | Should -Be '![photo](_attachments/b0000000%20photo.png)'
    }
    It 'adds ../ for notes inside sub-notebooks' {
        $md = Convert-JoplinLinks -Markdown "![photo](:/$pic)" -ResourcePaths $res -FromFolder 'Recipes Mum Gran\Soups'
        $md | Should -Be '![photo](../../_attachments/b0000000%20photo.png)'
    }
    It 'turns a link to a shared note into its title in PDF mode' {
        $md = Convert-JoplinLinks -Markdown '[how to](:/a0000000000000000000000000000004)' -NoteTargets $targets
        $md | Should -Be 'how to *(see the note "Adobo")*'
    }
    It 'keeps a real link to a shared note in web page mode' {
        $md = Convert-JoplinLinks -Markdown '[how to](:/a0000000000000000000000000000004)' -NoteTargets $targets -Mode html
        $md | Should -Be '[how to](Recipes%20Mum%20Gran/Adobo.pdf)'
    }
    It 'never shows the id or the link words of a private note' {
        $md = Convert-JoplinLinks -Markdown "see [my secret](:/$privateId) and ![x](:/$privateId) and :/$privateId" -NoteTargets $targets
        $md | Should -Not -Match $privateId
        $md | Should -Not -Match 'my secret'
        $md | Should -Be 'see *(link not shared)* and *(picture not shared)* and (link not shared)'
    }
    It 'hides the words of a private link written as HTML, and keeps a shared one' {
        $md = Convert-JoplinLinks -Markdown "<a href=`":/$privateId`">My <b>diary</b></a> and <a href=`":/a0000000000000000000000000000004`">Adobo</a>" -NoteTargets $targets -Mode html
        $md | Should -Be '<em>(link not shared)</em> and <a href="Recipes%20Mum%20Gran/Adobo.pdf">Adobo</a>'
    }
    It 'handles pictures written as HTML' {
        $md = Convert-JoplinLinks -Markdown "<img src=`":/$pic`" width=`"200`">" -ResourcePaths $res
        $md | Should -Be '<img src="_attachments/b0000000%20photo.png" width="200">'
        Convert-JoplinLinks -Markdown "<img src=`":/$privateId`">" | Should -Be '<img src="#">'
    }
    It 'leaves normal web links alone' {
        Convert-JoplinLinks -Markdown '[site](https://joplinapp.org/)' | Should -Be '[site](https://joplinapp.org/)'
    }
}

Describe 'Compare-ReadingCopyState' {
    It 'finds new, changed and removed notes' {
        $plan = New-ExportPlan -Folders $fixture.folders -Notes $fixture.notes -RootId $rootId
        $previous = @{
            'a0000000000000000000000000000001' = @{ UpdatedTime = 1762300000000; Title = 'Welcome' }
            'a0000000000000000000000000000004' = @{ UpdatedTime = 1700000000000; Title = 'Adobo' }
            'a0000000000000000000000000000099' = @{ UpdatedTime = 1700000000000; Title = 'Old note' }
        }
        $c = Compare-ReadingCopyState -Plan $plan -Previous $previous
        $c.New | Sort-Object | Should -Be @('Chicken soup?', 'Welcome')
        $c.Changed | Should -Be @('Adobo')
        $c.Removed | Should -Be @('Old note')
        $c.Unchanged | Should -Be @('a0000000000000000000000000000001')
    }
}

Describe 'New-IndexMarkdown' {
    BeforeAll {
        $plan = New-ExportPlan -Folders $fixture.folders -Notes $fixture.notes -RootId $rootId
        $changes = [pscustomobject]@{ New = @('Chicken soup?'); Changed = @(); Removed = @('Old *note*') }
    }
    It 'lists what changed and every note' {
        $md = New-IndexMarkdown -NotebookTitle 'Family' -Plan $plan -Changes $changes
        $md | Should -Match '\*\*New:\*\* Chicken soup\?'
        $md | Should -Match 'Old \\\*note\\\*'
        $md | Should -Match 'All notes \(4\)'
        $md | Should -Not -Match 'My diary'
    }
    It 'says so when nothing changed' {
        $none = [pscustomobject]@{ New = @(); Changed = @(); Removed = @() }
        New-IndexMarkdown -NotebookTitle 'Family' -Plan $plan -Changes $none | Should -Match 'Nothing changed'
    }
    It 'makes clickable links in web page mode' {
        $md = New-IndexMarkdown -NotebookTitle 'Family' -Plan $plan -Changes $changes -Extension html
        $md | Should -Match '\[Adobo\]\(Recipes%20Mum%20Gran/Adobo\.html\)'
    }
}

Describe 'New-NoteHtml' {
    It 'escapes the title so it cannot break the page' {
        $html = New-NoteHtml -Title '<b>Hi</b> & bye' -BodyHtml '<p>x</p>' -UpdatedTime 1762300000000
        $html | Should -Match '&lt;b&gt;Hi&lt;/b&gt; &amp; bye'
        $html | Should -Match 'reading copy'
    }
}

Describe 'Daily task scripts' {
    It '<_> has no syntax errors and needs -Output' -ForEach @('run-daily.ps1', 'register-daily-task.ps1') {
        $path = Join-Path $PSScriptRoot "..\schedule\$_"
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
        $output = $ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Output' }
        $output | Should -Not -BeNullOrEmpty
        $output.Attributes.NamedArguments.ArgumentName | Should -Contain 'Mandatory'
    }
}

Describe 'schedule\run-daily.ps1 (run with a fake tool, Joplin is not used)' {
    BeforeAll {
        function Invoke-DailyRun([string]$FakeTool) {
            # A copy of run-daily.ps1 next to a fake joplin-reading-copy.ps1, with
            # its log in the test folder. Returns the exit code and the log lines.
            $home_ = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $home_ 'schedule'), (Join-Path $home_ 'appdata') | Out-Null
            Copy-Item (Join-Path $PSScriptRoot '..\schedule\run-daily.ps1') (Join-Path $home_ 'schedule')
            Set-Content -Path (Join-Path $home_ 'joplin-reading-copy.ps1') -Value $FakeTool
            $old = $env:LOCALAPPDATA
            $env:LOCALAPPDATA = Join-Path $home_ 'appdata'
            try {
                & pwsh -NoProfile -File (Join-Path $home_ 'schedule\run-daily.ps1') -Output (Join-Path $home_ 'out') | Out-Null
                $code = $LASTEXITCODE
            } finally { $env:LOCALAPPDATA = $old }
            [pscustomobject]@{ Code = $code; Log = @(Get-Content (Join-Path $home_ 'appdata\joplin-reading-copy\last-run.txt')) }
        }
    }
    It 'writes the error and exit code 3 when the tool stops with an error' {
        $run = Invoke-DailyRun 'param($Notebook, $Output) throw "no answer from http://127.0.0.1:41184/notes?token=SECRET123&page=1"'
        $run.Code | Should -Be 3
        $run.Log[-1] | Should -BeLike 'Exit code 3 *'
        $run.Log[-2] | Should -BeLike 'Stopped with an error: no answer from *'
    }
    It 'never writes the access key to the log' {
        $run = Invoke-DailyRun 'param($Notebook, $Output) throw "no answer from http://127.0.0.1:41184/notes?token=SECRET123&page=1"'
        ($run.Log -join "`n") | Should -Not -Match 'SECRET123'
        ($run.Log -join "`n") | Should -Match 'token=\(hidden\)&page=1'
    }
    It 'keeps the exit code of the tool: <Code>' -ForEach @(@{ Code = 0 }, @{ Code = 1 }, @{ Code = 2 }) {
        $run = Invoke-DailyRun "param(`$Notebook, `$Output) Write-Host 'ran'; exit $Code"
        $run.Code | Should -Be $Code
        $run.Log[-1] | Should -BeLike "Exit code $Code *"
        $run.Log | Should -Contain 'ran'
    }
    It 'counts a run with no exit code as 0' {
        (Invoke-DailyRun 'param($Notebook, $Output) Write-Host "ran"').Code | Should -Be 0
    }
}

Describe 'A run where Joplin fails for one note' {
    BeforeAll {
        $tool = Join-Path $PSScriptRoot '..\joplin-reading-copy.ps1'
        $plan = New-ExportPlan -Folders $fixture.folders -Notes $fixture.notes -RootId $rootId
        $out = Join-Path $TestDrive 'copy'
        $appData = Join-Path $TestDrive 'appdata'
        $failFor = Join-Path $TestDrive 'fail-for.txt'   # the id of the note whose calls fail

        # A stand-in for Joplin on a free port. It answers from the fixture.
        $probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $probe.Start()
        $port = $probe.LocalEndpoint.Port; $probe.Stop()
        $joplin = Start-ThreadJob -ArgumentList $port, (Join-Path $PSScriptRoot 'fixtures\sample-notebook.json'), $failFor {
            param($port, $fixturePath, $failFor)
            $data = Get-Content $fixturePath -Raw | ConvertFrom-Json
            $http = [Net.HttpListener]::new(); $http.Prefixes.Add("http://127.0.0.1:$port/"); $http.Start()
            try {
                while ($true) {
                    $c = $http.GetContext(); $path = $c.Request.Url.AbsolutePath.Trim('/')
                    $bad = if (Test-Path $failFor) { (Get-Content $failFor -Raw).Trim() } else { '' }
                    $answer = if ($path -eq 'stop') { $null }
                        elseif ($path -eq 'ping') { 'JoplinClipperServer' }
                        elseif ($bad -and $path -like "notes/$bad*") { $c.Response.StatusCode = 500; 'no answer' }
                        elseif ($path -eq 'folders') { @{ items = @($data.folders); has_more = $false } | ConvertTo-Json -Depth 5 }
                        elseif ($path -eq 'notes') { @{ items = @($data.notes); has_more = $false } | ConvertTo-Json -Depth 5 }
                        elseif ($path -like 'notes/*/resources') { '{"items":[],"has_more":false}' }
                        else { '{"body":"text of the note"}' }
                    $bytes = [Text.Encoding]::UTF8.GetBytes([string]$answer)
                    $c.Response.OutputStream.Write($bytes, 0, $bytes.Length); $c.Response.Close()
                    if ($path -eq 'stop') { break }
                }
            } finally { $http.Stop() }
        }

        function Invoke-Copy {
            param([string]$FailingNote)
            Set-Content $failFor $FailingNote
            $old = $env:LOCALAPPDATA; $env:LOCALAPPDATA = $appData
            try { & pwsh -NoProfile -File $tool -Notebook Family -Output $out -Format html -Token x -Port $port | Out-Null; $code = $LASTEXITCODE }
            finally { $env:LOCALAPPDATA = $old }
            $state = Get-Content (Get-ChildItem (Join-Path $appData 'joplin-reading-copy') -Filter 'state-*.json').FullName -Raw | ConvertFrom-Json -AsHashtable
            [pscustomobject]@{ Code = $code; Notes = $state.Notes }
        }
        $first = Invoke-Copy ''
    }
    AfterAll {
        try { Invoke-WebRequest "http://127.0.0.1:$port/stop" -TimeoutSec 5 | Out-Null } catch { }
        $joplin | Remove-Job -Force
    }
    It 'makes a file for every note when Joplin answers' {
        $first.Code | Should -Be 0
        foreach ($p in $plan) { Join-Path $out $first.Notes[$p.Id].Path | Should -Exist }
    }
    It 'keeps the file and the record of the <Which> note when its call fails' -ForEach @(@{ Which = 'first'; Index = 0 }, @{ Which = 'last'; Index = -1 }) {
        $note = $plan[$Index]
        $run = Invoke-Copy $note.Id
        $run.Code | Should -Be 1
        Join-Path $out $first.Notes[$note.Id].Path | Should -Exist
        $run.Notes[$note.Id].Title | Should -Be $note.Title
        $run.Notes[$note.Id].Path | Should -Be $first.Notes[$note.Id].Path
    }
}
