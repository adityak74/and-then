# Stands in for an assistant when the app is tried out on a build machine: it answers each kind of question with fixed words.
$q = [Console]::In.ReadToEnd()
$first = 'The kettle had been on for an hour before anyone noticed.'
$schema = $q.Substring($q.LastIndexOf('JSON schema:') + 12)
$o = if ($schema.Contains('"back"')) {
  @{ quote = $first; alt = 'A kettle steaming on a stove by a window at dusk'; mood = '#C98A3D'; cast = @()
     back = '<defs><linearGradient id="w" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2B3A55"/><stop offset="1" stop-color="#C98A3D"/></linearGradient></defs><rect x="-60" y="-60" width="1020" height="1320" fill="url(#w)"/><rect x="250" y="140" width="400" height="430" fill="#F3D9A4"/><path d="M450 140V570M250 355H650" stroke="#4A3526" stroke-width="18"/>'
     mid = '<rect x="-60" y="860" width="1020" height="400" fill="#3A2A22"/><rect x="120" y="830" width="660" height="50" rx="8" fill="#6B4A36"/>'
     front = '<path d="M300 830C280 640 360 590 450 590S620 640 600 830Z" fill="#B5432E"/><path d="M590 700L700 640L690 700L600 770Z" fill="#B5432E"/><circle cx="450" cy="580" r="22" fill="#1F1A17"/><path d="M700 620C730 560 690 520 730 450" stroke="#F6EFE2" stroke-width="16" stroke-opacity="0.7" fill="none" stroke-linecap="round"/>' }
} elseif ($schema.Contains('"directions"')) { @{ directions = @(@{ label = 'Stay with the kettle'; text = 'What does the kitchen sound like once it is off?' }, @{ label = 'Go back an hour'; text = 'Who put it on, and what were they expecting?' }, @{ label = 'Let someone in'; text = 'The door opens before she can put the second cup away.' }) }
} elseif ($schema.Contains('"claims"')) { @{ claims = @(@{ claim = 'A kettle can boil for an hour'; verdict = 'unclear'; note = 'It depends on how much water it holds.'; sources = @() }); nothing_to_check = '' }
} elseif ($schema.Contains('"elements"')) {
  if ($q.Contains($first) -and -not $q.Contains('Mara (')) { @{ elements = @(@{ ref = 'n1'; kind = 'person'; name = 'Mara'; aliases = @(); line = 'Sets out two cups by habit'; quote = 'Mara set out two cups' }); notes = @(@{ about = 'n1'; standing = 'inferred'; text = 'She may be missing someone.'; quote = 'before she remembered'; look = $false }); links = @(); events = @(@{ text = 'Mara sets out two cups.'; when = ''; who = @('n1'); quote = 'Mara set out two cups' }); questions = @(@{ text = 'Who was the second cup for?'; quote = 'two cups before she remembered' }); answers = @(); same = @(); clashes = @() } }
  else { @{ elements = @(); notes = @(); links = @(); events = @(); questions = @(); answers = @(); same = @(); clashes = @() } }
} elseif ($schema.Contains('"working"')) { @{ working = @(@{ text = 'One plain verb lets the habit show before the loss does.'; quote = 'set out two cups' }); questions = @(@{ text = 'What does she do with the second cup?'; quote = 'two cups' }); clashes = @() }
} elseif ($schema.Contains('"ideas"')) { @{ ideas = @(@{ text = 'The second cup might be for a neighbour.'; quote = 'two cups' }) }
} elseif ($schema.Contains('"others"')) { @{ person = 'The neighbour'; text = 'Through the wall I could hear it going, that thin complaint, and I thought: she has fallen asleep again, or she is standing there. I had my hand on the door twice.'; others = @('The second cup', 'Her brother') }
} elseif ($schema.Contains('"tags"')) { @{ tags = @('Kettle', 'plot') }
} else { $r = @{}; foreach ($k in ($schema | ConvertFrom-Json).required) { $r[$k] = 'Whose cup is the second one?' }; $r }
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$o | ConvertTo-Json -Depth 8 -Compress
