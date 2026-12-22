# Finds when each word of a known line is spoken in a wav, using the recogniser built into Windows.
# powershell -File words.ps1 LINE.wav LINE.txt OUT.json
param([string]$Wav, [string]$TextFile, [string]$Out, [string]$Language = "en-US")
Add-Type -AssemblyName System.Speech
$line = [IO.File]::ReadAllText($TextFile, [Text.Encoding]::UTF8).Replace([string][char]0x2019, "'")
$culture = [Globalization.CultureInfo]$Language
$engine = New-Object System.Speech.Recognition.SpeechRecognitionEngine($culture)
# Any unbroken run of the line's words may be heard between two pauses.
$words = @((($line -replace "[^\w' ]", " ") -replace "\s+", " ").Trim() -split " ")
$runs = New-Object System.Speech.Recognition.Choices
for ($i = 0; $i -lt $words.Count; $i++) {
    for ($j = $i; $j -lt $words.Count; $j++) { $runs.Add([string]($words[$i..$j] -join " ")) }
}
$builder = New-Object System.Speech.Recognition.GrammarBuilder
$builder.Culture = $culture
$builder.Append($runs)
$engine.LoadGrammar((New-Object System.Speech.Recognition.Grammar($builder)))
$engine.EndSilenceTimeout = [TimeSpan]::FromSeconds(0.15)
$engine.EndSilenceTimeoutAmbiguous = [TimeSpan]::FromSeconds(0.25)
$engine.SetInputToWaveFile($Wav)
$private = [Reflection.BindingFlags]"NonPublic,Instance"
$startField = [System.Speech.Recognition.RecognizedWordUnit].GetField("_audioPosition", $private)
$lengthField = [System.Speech.Recognition.RecognizedWordUnit].GetField("_audioDuration", $private)
$found = New-Object Collections.ArrayList
$misses = 0
while ($misses -lt 4) {
    try { $heard = $engine.Recognize() } catch [InvalidOperationException] { break }  # the wav has ended
    if ($null -eq $heard) { $misses++; continue }
    $misses = 0
    # Its clock restarts after a pause, so the caller finds the phrase by its sound.
    $sound = New-Object IO.MemoryStream
    $heard.Audio.WriteToAudioStream($sound)
    $list = New-Object Collections.ArrayList
    foreach ($word in $heard.Words) {
        [void]$list.Add(@{ word = $word.Text; sounds = $word.Pronunciation; confidence = $word.Confidence
            start = $startField.GetValue($word).TotalSeconds; length = $lengthField.GetValue($word).TotalSeconds })
    }
    [void]$found.Add(@{ words = @($list); rate = $heard.Audio.Format.SamplesPerSecond
        bits = $heard.Audio.Format.BitsPerSample; pcm = [Convert]::ToBase64String($sound.ToArray()) })
}
[IO.File]::WriteAllText($Out, (ConvertTo-Json @($found) -Compress -Depth 5), (New-Object Text.UTF8Encoding($false)))
