import ATCore

/// Original drafts for judging how well a story is understood. Each part is what the writer adds in one sitting.
struct TestDraft: Sendable { var name: String, title: String, kind: WorkKind, parts: [String] }

enum Drafts {
  static let station = TestDraft(name: "station", title: "The Last Platform", kind: .story, parts: [
    """
    # The Station

    Aditya walked into the abandoned railway station. He hadn't been here since his sister disappeared twelve years ago.

    A woman was sitting on the old wooden bench. She looked at him and said, "You're late, Aditya."

    He froze. Nobody knew his name here.
    """,
    """
    "Do I know you?" he asked.

    The woman folded her grey shawl over her knees. A thin white scar ran along her left hand. "The tea stall is still open," she said. When he asked her about his sister, she watched the rails and talked about the rain.

    A boy brought two glasses of tea, took the coins and left.
    """,
    """
    # The Letter

    His mother kept Leela's room locked. Leela had been nineteen when she went, and the calendar on her wall still said June.

    "Leave it, Adi," his mother said from the stairs. He had already found the key. Under the drawer paper lay a letter with a stationmaster's stamp on it, addressed to nobody. It said only: *The 9.40 does not stop any more. Come anyway.*
    """,
    """
    # The Bench

    She was there again on Sunday, in the same grey shawl.

    "Your sister sat where you are sitting," the woman said. "I sold her the ticket. My name is Mira Sen, and I was the last stationmaster here."

    Aditya put the letter on the bench between them. Mira did not need to read it. "I wrote that," she said. "Leela asked me to. She was not taken, Adi. She left."
    """,
    """
    # The 9.40

    He could not sleep. Leela had been sixteen when she went, a child, and Mira had sold a child a ticket.

    On the platform Mira held out her right hand, the white scar bright in the lamp. "She writes to me every June," she said. "She asked me to wait here until you came looking for her, and not for the girl you remember."

    The 9.40 came through without slowing. In the last lit window a woman lifted her hand. Aditya lifted his.
    """,
  ])

  static let article = TestDraft(name: "article", title: "Who Owns the Night?", kind: .article, parts: [
    """
    # Who Owns the Night?

    Our town replaced its street lamps last spring. The new ones are white, cheap and very bright. The council says they save 40,000 euros a year. Nobody asked the moths.

    I think we lit the wrong thing. A lamp should light the path, not the sky, and most of ours do both.

    Ilse Brandt, who has counted moths in the churchyard since 1998, showed me her notebooks. In 2023 she counted 212 in one night in June. This June, under the new lamps, she counted 61. "I am not a scientist," she says. "I am a woman with a sheet and a torch."
    """,
    """
    ## What the council says

    Jonas Falk, who runs the lighting office, does not dispute the numbers. He says one bad summer proves nothing, and that people feel safer. A survey by the police found that 7 in 10 residents like the new light. It did not ask whether they had been robbed less.

    The savings, he admits, are nearer 25,000 euros once the loan for the lamps is counted.

    Brandt wants the lamps dimmed after midnight. Falk says the lamps can do it. Nobody has decided who would turn the dial.
    """,
  ])

  static let screenplay = TestDraft(name: "screenplay", title: "Low Water", kind: .screenplay, parts: [
    """
    EXT. HARBOUR - DAWN

    Fog. A trawler, the PETREL, knocks against the quay. NORA (50s, oilskins, one glove) ties it off alone.

    TOM, a young constable, stands under the lamp with a notebook.

    TOM
    You went out with three, Mrs Hale.

    NORA
    I came back with the boat.

    A DOCKER wheels past a barrow of ice.

    INT. HARBOUR OFFICE - LATER

    Tom lays a wet glove on the desk. Nora does not look at it.

    TOM
    Your brother's?

    NORA
    Danny's in Leith. Has been since Sunday.
    """,
    """
    INT. NORA'S KITCHEN - NIGHT

    A pan of soup. Two bowls. DANNY (40s, a bandaged ear) eats fast.

    DANNY
    Does he know?

    NORA
    He knows about the glove.

    A knock. Danny takes his bowl and goes down into the cellar. Nora opens the door. Tom, hat in hand.

    TOM
    There was nobody of that name in Leith, Mrs Hale.
    """,
  ])

  static let hindi = TestDraft(name: "hindi", title: "आख़िरी घंटी", kind: .story, parts: [
    """
    # पहला दिन

    रफ़ीक ने तीस साल तक स्कूल की घंटी बजाई थी। आज घंटी अपनी जगह पर नहीं थी।

    आँगन में एक बूढ़ी औरत नीम के नीचे बैठी थी। उसके हाथ में घंटी की रस्सी थी। उसने कहा, "देर कर दी, रफ़ीक मियाँ।" रफ़ीक ने उसे पहले कभी नहीं देखा था।
    """,
    """
    # दूसरा दिन

    वह औरत फिर वहीं थी। "मेरा नाम ज़ुबैदा है," उसने कहा। "यह घंटी मेरे अब्बा ने ढाली थी। आपसे पहले वही इसे बजाते थे।"

    रफ़ीक ने पूछा कि घंटी कहाँ है। ज़ुबैदा ने रस्सी समेटी और नीम की जड़ों की ओर देखने लगी।
    """,
  ])
  static let all = [station, article, screenplay, hindi]
}
