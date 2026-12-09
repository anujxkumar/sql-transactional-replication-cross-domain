<#
.SYNOPSIS
    Checks the basics for SQL Server replication between two servers (read-only, except a test file).

.DESCRIPTION
    - Shows @@SERVERNAME and the Windows name of both servers.
    - Resolves each server name and tests TCP 1433.
    - Optionally tests a SQL login against the Subscriber.
    - Optionally writes and deletes a test file on the snapshot share.

.EXAMPLE
    .\Test-ReplicationPrereqs.ps1 -Publisher SQLSRC01 -Subscriber AZSQL01 -SnapshotShare \\SQLSRC01\ReplData -SqlLogin repl_sub

.NOTES
    Uses System.Data.SqlClient (built into Windows PowerShell 5.1). Run as the account the
    replication agents use when testing the share.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Publisher,
    [Parameter(Mandatory)] [string] $Subscriber,
    [string] $SnapshotShare,
    [string] $SqlLogin,
    [int] $Port = 1433
)

function Invoke-Scalar([string] $server, [string] $query, [pscredential] $cred) {
    $cs = if ($cred) {
        "Server=$server;Database=master;User ID=$($cred.UserName);Password=$($cred.GetNetworkCredential().Password);Connect Timeout=10"
    } else { "Server=$server;Database=master;Integrated Security=SSPI;Connect Timeout=10" }
    $cn = New-Object System.Data.SqlClient.SqlConnection $cs
    try { $cn.Open(); $cmd = $cn.CreateCommand(); $cmd.CommandText = $query; $cmd.ExecuteScalar() }
    catch { "ERROR: $($_.Exception.Message)" }
    finally { $cn.Dispose() }
}

foreach ($s in $Publisher, $Subscriber) {
    Write-Host "== $s" -ForegroundColor Cyan
    $ip = try { (Resolve-DnsName $s -ErrorAction Stop | Where-Object IPAddress | Select-Object -First 1).IPAddress } catch { 'NOT RESOLVED' }
    "Resolves to : $ip"
    "TCP $Port    : $((Test-NetConnection $s -Port $Port -WarningAction SilentlyContinue).TcpTestSucceeded)"
    "@@SERVERNAME (Windows auth): $(Invoke-Scalar $s 'SELECT @@SERVERNAME' $null)"
    "Machine name               : $(Invoke-Scalar $s "SELECT CAST(SERVERPROPERTY('MachineName') AS sysname)" $null)"
}

if ($SqlLogin) {
    Write-Host "== SQL login $SqlLogin on $Subscriber" -ForegroundColor Cyan
    $cred = Get-Credential -UserName $SqlLogin -Message "Password for SQL login $SqlLogin"
    "Login test: $(Invoke-Scalar $Subscriber 'SELECT SUSER_SNAME()' $cred)"
}

if ($SnapshotShare) {
    Write-Host "== Snapshot share $SnapshotShare (as $env:USERDOMAIN\$env:USERNAME)" -ForegroundColor Cyan
    $f = Join-Path $SnapshotShare "repltest_$([guid]::NewGuid().ToString('N')).txt"
    try { 'test' | Set-Content $f -ErrorAction Stop; Remove-Item $f; 'Write/delete OK' }
    catch { "FAILED: $($_.Exception.Message)" }
}

'If @@SERVERNAME differs from the machine name, fix it before configuring replication.'
'If Windows auth fails across domains (SSPI errors), use SQL authentication for the Subscriber connection.'
