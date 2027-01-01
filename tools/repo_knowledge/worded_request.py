"""Is a merchandise request written in everyday words?

One sentence that asks for something to be made, added, set up, opened,
changed, moved, removed or assigned, and that names a division and a product
category or Product Type, is a merchandise request. The chat check, the check
before a tool runs and the receiver all use this one rule.

Names come from popcre/shared-db main, docs/business-rules/:
- merchandise-and-product-taxonomy.md, "Product categories we produce", "What
  each division produces", "Countdown and perpetual calendars" and "mgCategory";
- erp-orders-and-source-meaning-part-2.md, "The divisions: four exist, three are ours";
- standard-terms.md, "Products and descriptions".

A match grants and refuses nothing by itself: it says the text needs a check.

A chat reply on the user's own screen mostly reports on this very work. In one of more
than WHOLE words, only a sentence that tells the reader to act counts (`chat=True`): "set
to None instead of the finish requested" is a report. Files, sends and the receiver
always use the full rule.
"""

from __future__ import annotations

from functools import lru_cache
import re

DIVISION = re.compile(r"""(?xm)
    \b(?i:(?:CW|SP|EH|EP)[\s-]?0{1,2}1)\b
  | \b(?i:spruce|sprc\b)
  | \b(?i:edge[\s-]?home)\b
  | \b(?i:pop[\s-]+creations?)\b
  | \b(?i:pop)\b(?![-\s]?(?i:ups?|over|out|off|quiz)\b) | \b(?i:set\s+pop\s+up)\b
  | \b(?i:(?:sp|spr|eh|cw)\s+(?:lic|gen)\w*) | \b(?i:to|for|in|into|under|from)\s+(?i:sp|eh|cw)\b
  | \b(?i:(?:non[\s-]?licensed|unlicensed|generic|licensed)\s+(?:division|side|line|business|brand|range))\b
""")
PRODUCT = re.compile(r"""(?xi)
    \bwall[\s-]?(?:arts?|d[eé]cors?|decorations?|pieces?|hangings?|plaques?)\b | \bwalls?\b
  | \btable[\s-]?tops?\b
  | \bclocks?\b
  | \bstorage\b | \b(?:soft|hard)[\s-]?(?:stor\w*|stg)\b
  | \bwork[\s-]?spaces?\b
  | \bstation[ae]r(?:y|ies)\b
  | \bfloor(?:s|ings?|[\s-]?cov\w*)?\b | \bflr\b | \brugs?\b
  | \bgarden(?:s|ing)?\b
  | \bplaques?\b | \bstretch(?:ed)?\b | \bframed\b | \b(?:photo|picture)[\s-]?frames?\b
  | \bdesk[\s-]?(?:acc\w*|organi[sz]ers?)
  | \b(?:countdown|perpetual|block)\s+calendars?\b | \bcanvas(?:es)?\b | \bgrowth\s+charts?\b
""")
# Product Types that are also everyday words count only when written as a product.
KIND = r"(?i:(?:merch\w*\s+|mdse\s+|prod(?:uct)?\s+)?(?:types?|groups?|grp|categor(?:y|ies)|cat|codes?|products?|lines?|items?|options?|sub-?types?))"
PLAIN_TYPE = re.compile(rf"""(?x)
    \b(?i:(?:box|block|object|functional)(?:e?s)?[\s-]+(?:signs?|d[eé]cor|pieces?) | shadow[\s-]?box(?:es)? | decorative\s+objects?)\b |
    \b(?i:box|block|object|functional)(?:e?s)?\s+{KIND}\b
  | \b{KIND}\s+(?:(?i:called|named|for|of)\s+)?["'(]?(?i:box|block|object|functional)(?:e?s)?\b
  | (?<=[a-z,]\s)["'(]?(?:Box|Block|Object|Functional)(?:e?s)?\b
  | ^\W*(?:Box|Block|Object|Functional)(?:e?s)?\s*(?:[-–—:>,(]|\b(?:to|from|in|for|under)\b)
  | \b(?i:(?:add|drop|move|remove|open|put|assign|delete|create)\s+(?:the\s+|a\s+|an\s+)?(?:box|block|object|functional)\s+(?:to|from|in|into|for|under|out|on))\b
""")

VERB = (r"(?:add|create|assign|remove|delete|insert|introduce|register|rename|re-?assign|retire|discontinue"
        r"|re-?classify|re-?code|relocate|establish|generate|duplicate|(?:re|de)?-?activate|enable|disable|eliminate"
        r"|append|transfer|convert|merge|swap|replace|migrate|expand|extend|launch|request|scrap|submit)")
# Also nouns or ordinary words, so their place in the sentence has to make them a request.
LOOSE = (r"(?:make|open|change|move|update|put|get|give|have|build|start|begin|switch|turn|take|carry|include|allow"
         r"|let|place|shift|drop|split|bring|set|order|approve|enter|cut|close|import|load|adjust|edit|modify"
         r"|correct|fix|define|spin|slot|prepare|arrange|sort|rework|throw|toss|stick|hook|kill|chg|rm|del|setup)")
# In a short note these nouns are the request: "POP garden category removal".
NOTED = (r"(?:addition|creation|removal|deletion|assignment|re-?assignment|(?:de)?-?activation|relocation|transfer"
         r"|opening|set-?up|change|move|update|rename|re-?classification|request|req|addn|new|urgent|asap)")
DONE = (r"(?:added|created|assigned|removed|deleted|inserted|introduced|registered|renamed|re-?assigned|retired"
        r"|discontinued|re-?classified|re-?coded|relocated|established|(?:re|de)?-?activated|enabled|disabled"
        r"|transferred|converted|merged|swapped|replaced|migrated|expanded|extended|launched|made|opened|changed"
        r"|moved|updated|put|built|started|switched|turned|placed|shifted|dropped|split|set[\s-]?up|imported|closed"
        r"|adjusted|edited|modified|corrected|entered|included|defined|prepared|arranged|sorted|given|taken|made)")
DOING = (r"(?:adding|creating|assigning|removing|deleting|inserting|introducing|registering|renaming|reassigning"
         r"|retiring|making|opening|changing|moving|updating|putting|getting|having|building|starting|switching"
         r"|placing|shifting|dropping|splitting|setting[\s-]?up|launching|expanding|extending|transferring|replacing)")
CLAUSE = r"(?:^|[.:;,!?()\"'–—-]\s*|\b(?:and|then|also|so|now|next|first|instead|or|hey|hi|yo|ok|okay)\s+)"
WHO = r"(?:you|u|ya|y'all|we|i|they|someone|somebody|anyone|us|them|the\s+team|the\s+staff)"
SOFT = r"(?:(?:please|pls|plz|kindly|also|just|now|to|go\s+ahead\s+and)\s+)*"
# An order can use any verb: "yank the plaque type out of POP". These words open a statement instead.
ORDER = (r"(?!(?:in|on|at|for|from|to|of|by|with|under|over|after|before|as|if|when|while|once|since|until|because|than|like"
         r"|is|are|was|were|be|has|have|had|does|did|not|only|both|and|or|but|so|that|which|who|what|where|how|why|this"
         r"|these|those|all|also|now|then|here|there|per|via|about|into|across|inside|within|between|it|they|we|i|you"
         r"|the|a|an|no|yes|still|even|just|half|most|some|each|every|any)\b)[a-z]+(?<!ed)(?<!s)(?<!ly)(?<!ing)"
         r"(?:\s+(?:up|out|off|down|over))?\s+(?:the|a|an|our|my|all|another|any)\b")
# "Do not add" asks for nothing. "Why not add" and "can't we add" do.
NEGATED = re.compile(r"(?i)(?<!why )\b(?:(?:do|does|did|will|must|should|may|can) ?not|(?:do|does|did|must|should|ca|wo)n't"
                     r"|never|not|no need to|nothing to|without)\s+(?:to\s+|be\s+|ever\s+)?$")
ASKS = tuple(re.compile(pattern, re.I) for pattern in (
    rf"\b{VERB}\b",
    rf"{CLAUSE}{SOFT}(?:let's\s+|lets\s+)?{LOOSE}\b",
    rf"\b(?:to|please|pls|plz|kindly|let's|lets|can|could|would|should|must|shall|may|might|you'd|we'd)\s+{SOFT}{LOOSE}\b",
    rf"\b(?:can|could|would|should|must|shall|will|may|might|do|if|when|have|need|want|ask|let|get)\s+{WHO}\s+{SOFT}{LOOSE}\b",
    r"\b(?:should|must|ought\s+to|needs?\s+to|ha(?:s|ve)\s+to)\s+(?:now\s+|also\s+|really\s+)?"
    r"(?:be|go|sit|live|fall|belong|come|become|appear|exist)\b",
    rf"\b(?:can|could|would|will|might|may|need|want|gonna\s+need)\s+{WHO}\s+(?!see\b|find\b|check\b)[a-z]+\b",
    rf"{CLAUSE}{SOFT}{ORDER}",
    r"\b(?:that|should|must|to|could|can|might)\s+(?:[\w'/&]+\s+){0,9}?be\s+(?:\w+ly\s+)?\w+ed\b",
    r"\b(?:missing|lack(?:s|ing)?|gap|considering|possib\w+|due\s+(?:to|for)|(?:still|yet)\s+to\s+be)\b",
    r"\brequest(?:s|ed)?\s+that\b",
    r"\b(?:would|could|might|will)\s+(?:\w+\s+){0,2}(?:help|benefit|make\s+sense|do\s+well)\b|\bif\b[^.!?]{1,80}\b(?:had|were|got)\b",
    r"\b(?:deserves?|time\s+(?:for|to|we|you)|ready\s+for|up\s+for|in\s+favou?r\s+of|instead\s+of|rather\s+than|better\s+off)\b",
    r"\b(?:please|pls|plz|kindly|needs?|needed|wants?|wanted|requires?|required|requesting|proposing)\b",
    r"\b(?:requests?\s+(?:for|to)|ask(?:s|ing)?\s+(?:for|to)|looking\s+(?:for|to)"
    r"|(?:would|i'd|we'd|they'd)\s+(?:also\s+|really\s+)?(?:like|love|appreciate))\b",
    r"\b(?:is\s+it\s+possible|any\s+chance|how\s+about|what\s+about|go\s+ahead|could\s+(?:\w+\s+)?use|gotta|wanna|hafta|oughta|lemme"
    r"|wish(?:es|ing|ed)?|wondering?|hop(?:e|es|ing)|suggest(?:ion|s|ed|ing)?|recommend\w*|appreciate\w*|gets?\s+its\s+own"
    r"|would\s+(?:\w+\s+)?be\s+(?:\w+\s+){0,2}(?:great|good|nice|helpful|ideal|better|useful|welcome|worth\w*)|might\s+be\s+worth)\b",
    rf"\bto\s+be\s+(?:\w+\s+){{0,2}}{DONE}\b",
    rf"\b(?:about|mind|consider|suggest|propose|recommend|start|like|worth|approve)\s+{DOING}\b",
    rf"{CLAUSE}(?:addition|creation|removal|set-?up|assignment|transfer|request|{DOING})\b",
))
SHORT, NOTE = 10, re.compile(rf"(?i)\b(?:{LOOSE}|{NOTED})\b")
WANTED = re.compile(r"(?i)\b(?P<frame>can|could|would|should|must|shall|will|may|might|needs?|wants?|have|has|got|ought|like"
                    rf"|love|let|get)\b(?P<gap>[^.!?]{{0,90}}?)\b{DONE}\b")
QUESTION = re.compile(r"(?i)\b(?:can|could|would|will|may|shall|should)\b[^.!?]*\?")
NEW = r"(?:new|another|additional|addl|extra|(?:one|1) more|second|third)"
# A division, a product and a word such as "group", "code" or "style" are a request unless the sentence describes or reports.
GROUP = re.compile(r"(?i)\b(?:merch\w*|groups?|grp|types?|categor(?:y|ies)|codes?|sub-?types?|style|(?:name|call)\s+(?:it|them|this))\b")
DESCRIBES = re.compile(rf"""(?xi)
    \b(?:was|were|did|{DONE}|sold|(?!(?:un)?licensed|framed|stretched|named|called)\w{{3,}}ed)\b | \b(?:has|have|had)\s+(?:now\s+|already\s+|just\s+)?(?:been|no|an?|the|\d+)\b
  | \b(?:not|never|cannot|no|none|\w+n't)\b
  | \b(?:makes?|made|produces?|covers?|contains?|includes?|exists?|means?|holds?|lists?|shows?|carr(?:y|ies)|sells?|uses?|says?
      |belongs?|matches|runs?|sits?|stays?|remains?|applies|allows?|refers?|represents?|comes?|works|passes|fails|equals)\b
  | \b(?:is|are|stays?|remains?)\s+(?:(?:now|still|already|both|all|only|currently|also|the|an?)\s+)*
      (?:in|on|at|under|valid|invalid|active|inactive|live|correct|wrong|right|allowed|unchanged|\d+|one|part|\w+ed)\b
""")
LINK = re.compile(r"(?i)\bhttps?://\S+|\]\([^)]*\)")
END = re.compile(r"(?<=[.!?])[\"')\]*_]*\s+(?=\S)")
BULLET = re.compile(r"(?i)^[\s>#|]*(?:[-*+•▪◦–—]\s+|\(?\d{1,2}[.)]\s+|\(?[a-z][.)]\s+|\[[ x]\]\s*)*")
SHORTENED = re.compile(r"(?i)\b(gen|lic|licd|stor|stg|div|grp|cat|mdse|spr|dept|acc|org|cov|flr|prod)\.(?!\w)")
POINTS = re.compile(r"(?i)\b(?:it|them|this|that|these|those|one|ones|both|there)\b")
ORDER_CELL = re.compile(rf"(?i)(?:please\s+)?(?:{VERB}|make|move|change|set[\s-]?up|put)(?:\s+new)?")
# An order, a polite request or a wish that something be done. Nouns such as "request 4" and "open items" are not.
OBJECT_START = r"(?:\s+(?:up|out|off|over|in))?\s+"
THING = rf"{OBJECT_START}(?:the|an?|one|our|all|this|these|those|it|them|another|any|both|new|more)\b"
BARE_ORDER = re.compile(rf"{CLAUSE}{SOFT}(?:let's\s+|lets\s+)?{LOOSE}{OBJECT_START}", re.I)
TELLS = tuple(re.compile(pattern, re.I) for pattern in (
    rf"{CLAUSE}{SOFT}(?:let's\s+|lets\s+)?(?:{VERB}(?<!request)\s+(?!(?:is|are|was|were|has|have|of|by)\b)[\w\"'(]|{LOOSE}{THING}|{ORDER})",
    rf"\b(?:please|pls|plz|kindly)\b(?!\s+(?:hold|wait|ignore|don't|do\s+not))",
    rf"\b(?:can|could|would|will)\s+{WHO}\s+{SOFT}(?:{VERB}|{LOOSE})\b",
    rf"\b(?:want|need|like|ask|tell|remember|forget)\s+(?:{WHO}\s+)?to\s+{SOFT}(?:{VERB}|{LOOSE})\b",
    rf"\b(?:should|must|needs?\s+to|ha(?:s|ve)\s+to)\s+(?:\w+\s+)?be\s+{DONE}\b",
    rf"\b(?:we|i|you|they)(?:'d)?\s+(?:need|want|like)\s+(?:[\w'/&-]+\s+){{1,6}}?{DONE}\b",
    rf"\b(?:why\s+not|(?:don't|do\s+not)\s+forget\s+to|possible\s+to)\s+(?:{VERB}|{LOOSE})\b",
))
# In a longer reply, a decision put to the owner and an item somebody else holds are status lines.
STATUS_LINE = re.compile(r"(?i)^[\s>*-]*(?:You\s*[—–-]\s.*\?|Waiting\s+on\s*[—–-]\s.*)[\s*]*$")
WHOLE = 40  # A reply of up to this many words can be nothing but the request, so the full rule reads it.
RUN, LIST = 4, 12  # lines one sentence may cover, and lines a heading speaks for


@lru_cache(4096)
def names_both(text: str) -> bool:
    return bool(DIVISION.search(text) and (PRODUCT.search(text) or PLAIN_TYPE.search(text)))


@lru_cache(4096)
def asks(text: str) -> bool:
    for pattern in (*ASKS, NOTE) if len(text.split()) <= SHORT else ASKS:
        if any(not NEGATED.search(text[:found.start()]) for found in pattern.finditer(text)):
            return True
    for found in WANTED.finditer(text):
        # "Has been added" reports. "Has to be added" and "have it added" ask.
        gap = found["gap"].lower().split()
        report = found["frame"].lower() in {"have", "has", "got"} and (
            not gap or gap[0] in {"been", "already", "just", "now", "also", "since", "all", "both"})
        if not report and not {"not", "never"} & set(gap):
            return True
    if QUESTION.search(text) or re.match(rf"(?i)\W*{NEW}\b", text):
        return True
    if GROUP.search(text) and not DESCRIBES.search(text):
        return True
    # A terse request may hold no verb: "Spruce Licensed: one more storage type".
    return any(re.search(rf"(?i)\b{NEW}\b", " ".join(text[:found.start()].split()[-3:]))
               for names in (PRODUCT, PLAIN_TYPE) for found in names.finditer(text))


@lru_cache(4096)
def tells(text: str) -> bool:
    """Does this sentence tell or ask the reader to do it, whatever else it reports?"""
    for found in BARE_ORDER.finditer(text):
        # "Open storage under Spruce" gives an order. "Open storage requests" can be a heading.
        product = PRODUCT.match(text, found.end()) or PLAIN_TYPE.match(text, found.end())
        if product and not NEGATED.search(text[:found.start()]) and re.match(
                r"(?i)\s+(?:to|into|under|in|for|from|out\s+of|on)\b", text[product.end():]):
            return True
    return any(not NEGATED.search(text[:found.start()]) for pattern in TELLS for found in pattern.finditer(text))


def row_asks(cells: list[str]) -> bool:
    """A table row asks when one cell is the order itself, or a whole request."""
    return names_both(" | ".join(cells)) and any(ORDER_CELL.fullmatch(cell.strip()) or worded_request(cell)
                                                 for cell in cells)


def pieces(text: str) -> list[tuple[str, bool]]:
    """Each sentence, and whether a full stop ends it."""
    found = []
    for line in text.splitlines():
        words = re.sub(r"[*_`|]+", " ", BULLET.sub("", line)).strip()
        if words:
            found += [(part, bool(re.search(r"[.!?][\"')\]]*$", part))) for part in map(str.strip, END.split(words))]
    return found


def sentences(parts: list[tuple[str, bool]]):
    """Each sentence, each short run of lines that no full stop divides, and each list line with its heading."""
    head = None
    for index, (words, ended) in enumerate(parts):
        yield words
        run = words
        for later, stop in parts[index + 1:index + RUN]:
            if ended:
                break
            run, ended = f"{run}, {later}", stop
            yield run
        if head is not None and index - head <= LIST:
            yield f"{parts[head][0]} {words}"
        if words.endswith(":"):
            head = index


def worded_request(text: str, chat: bool = False) -> bool:
    chat = chat and len(text.split()) > WHOLE
    asking = tells if chat else asks
    if chat:
        text = "\n".join(line for line in text.splitlines() if not STATUS_LINE.match(line))
    if not DIVISION.search(text):
        return False
    text = LINK.sub(" ", text.replace("\u2019", "'").replace("\u2018", "'"))
    text = SHORTENED.sub(r"\1", re.sub(r"\.{2,}|\u2026", ",", text))
    prose = []
    for line in text.splitlines():
        cells = [cell.strip(" *_`\"'") for cell in re.split(r"[|\t]", line.strip().strip("|"))]
        if len(cells) < 3:
            prose.append(line)
        elif row_asks(cells):
            return True
    parts = pieces("\n".join(prose))
    # Most of a long text is nowhere near a division's name.
    near = [index for index, (words, _) in enumerate(parts) if DIVISION.search(words)]
    if not near:
        return False
    keep = sorted({place for index in near for place in range(max(0, index - LIST), min(len(parts), index + LIST + 1))})
    parts = [parts[place] for place in keep]
    if any(names_both(sentence) and asking(sentence) for sentence in sentences(parts)):
        return True
    # "This is for Spruce Licensed. Please add a clock type." and "POP has no clocks group. Please add one."
    return any(names_both(f"{one} ; {two}") and any(
                   asking(part) and any(names.search(part) for names in (POINTS, DIVISION, PRODUCT, PLAIN_TYPE))
                   for part in (one, two)) for (one, _), (two, _) in zip(parts, parts[1:]))


# An order about one merchandise value may name no division: "Please request Metal for generic Object > Figural."
TYPES = (r"(?:stretched(?:/box)?|framed|plaques?|functional|other\s+(?:wall|tabletop|storage|workspace)|block|box|photo\s+frames?"
         r"|object|clocks?|(?:soft|hard|tbd)\s+storage|stationery\s+org|desk\s+acc\w*|floor\s+coverings?|garden)")
VALUE = re.compile(rf"""(?xi)
    \bMG\s?(?:0?[1-9]|10)\b | \bMG[\s-]+(?:codes?|values?|groups?|types?)\b
  | \bmerch(?:andise)?[\s-]+(?:codes?|values?|groups?)\b
  | \bcold\s?lion\s+(?:codes?|values?|groups?|types?|options?|choices?)\b
  | \b{TYPES}\s*(?:>|\u203a|\u00bb|\u2192|->)\s*\w
""")
THINGS = r"(?:codes?|values?|groups?|types?|sub-?types?|options?|choices?|categor(?:y|ies)|materials?|ones?|it|them|both)"
CHANGE_VALUE = (r"(?:request|create|add|submit|enter|file|raise|set\s+up|rename|remove|delete|retire|disable|enable|deactivate"
                r"|activate|assign|move|change|switch|turn|put|replace|merge|re-?code|re-?assign|make|open|get|order|ask\s+for)")
# "Add a note", "change your answer" and "open the Request MG Code page" change no value.
HARMLESS = (r"(?!\s+(?:(?:a|an|the|your|any|some|more|me|us)\s+)*(?:notes?|comments?|pictures?|photos?|images?|links?|answers?|repl(?:y|ies)"
            r"|lists?|pages?|screens?|files?|sheets?|details?|sure|access|request\s+MG\s+codes?\s+(?:page|screen))\b)")
VALUE_ORDER = tuple(re.compile(pattern, re.I) for pattern in (
    rf"\b(?:please|pls|plz|kindly)\s+(?:(?:also|just|now|go\s+ahead\s+and|help(?:\s+us|\s+me)?(?:\s+to)?)\s+)*{CHANGE_VALUE}\b{HARMLESS}",
    rf"\b(?:can|could|would|will)\s+(?:you|u|someone|we)\s+(?:(?:please|also|just|kindly|now)\s+)*{CHANGE_VALUE}\b{HARMLESS}",
    rf"\b(?:need|want|like|ask|asked|asking|remember|have)\s+(?:(?:you|carlos)\s+)?to\s+(?:(?:please|also)\s+)*{CHANGE_VALUE}\b{HARMLESS}",
    rf"\b(?:don't|do\s+not|never)\s+forget\s+to\s+{CHANGE_VALUE}\b{HARMLESS}",
    # At the start of a clause a noun is a heading: "Request 4", "Request MG Code has a fault", "Change to MG03".
    rf"{CLAUSE}{CHANGE_VALUE}\b(?!\s+(?:mg\s+codes?\b(?!\s*[:\"'])|\d+\b|to\b|of\b|from\b|is\b|was\b|has\b|page\b)){HARMLESS}",
    rf"\b(?:should|must|needs?\s+to|ha(?:s|ve)\s+to)\s+(?:\w+\s+)?be\s+{DONE}\b",
    rf"\b(?:should|must|needs?\s+to|ha(?:s|ve)\s+to)\s+(?:\w+\s+)?be\s+(?:requested|submitted|filed|raised)\b",
    rf"(?<!do )(?<!did )\b(?:we|i|they|coldlion|designflow)\s+(?:(?:still|also|now)\s+)*(?:needs?|wants?|requires?)\s+(?:\w+\s+){{0,3}}?(?:new|missing|another|additional)\b",
    r"\bplease\s+(?:use|go\s+to|open)\b[^.!?]{0,80}\bto\s+(?:request|create|add)\b",
))

# "Get back to me" orders nothing. The words after its "and" still can.
GET_BACK = re.compile(r"(?i)\bget\s+(?:back\s+(?:to|with)|in\s+touch\s+with)\s+(?:me|us|him|her|them|albert)\b"
                      r"(?:\s+(?:today|tomorrow|soon|asap|now|first|please|this\s+\w+|by\s+\w+|when\s+you\s+can"
                      r"|as\s+soon\s+as\s+possible))*(?:,?\s+(?:and|then)\b)*")
# The rest of a name after "Object > F" when it is a subject, not a statement: "Object > Figural is right".
PATH_END = re.compile(r"(?i)(?!.*\b(?:is|are|was|were|has|have|had|looks?|seems?|works?|needs?|should|can|will|does|did|do"
                      r"|match\w*|fits?)\b)\w*(?:\s*[\w/&'()>\u203a\u00bb\u2192+-]+){0,6}")
# An order with one of these words changes a value that exists, unless it also asks for a new one.
CHANGING = (r"(?:renam|remov|delet|retir|disabl|enabl|(?:de-?|re-?)?activat|assign|re-?assign|mov|chang|switch|turn|merg|re-?cod|replac"
            r"|updat|correct|edit|swap|transfer|relocat|convert|discontinu|drop|clos|split|shift)\w*")
NEW_VERB = re.compile(rf"""(?xi)
    \b(?:request|create|add|submit|enter|file|raise|introduce|set\s+up|make|ask\s+for)\b
    (?!\s+(?:mg\s+codes?\s+(?:page|screen)|(?:(?!(?:and|or|then)\b)\w+\s+){{0,3}}?(?:to\s+{CHANGING}|{CHANGING}|removal))\b){HARMLESS}
  | \b(?:be|get{HARMLESS}(?:\s+\w+){{1,14}}?)\s+(?:added|created|introduced|requested|submitted|filed|raised)\b
  | \b(?:needs?|wants?|requires?)\s+(?:\w+\s+){{0,2}}?(?:new|another|additional)\b
""")


def new_value_request(text: str) -> bool:
    """Is it an order for a new MG02 or MG03 value? Only the checker on the Teams server releases one (Q244).

    Each order is judged by its own sentence. One that names only other levels, or only renames, moves or
    switches off a value, is not.
    """
    for part in value_orders(text):
        levels = {int(level) for level in re.findall(r"(?i)\bMG\s?0?(10|[1-9])\b", part)}
        if (not levels or levels & {2, 3}) and (NEW_VERB.search(part) or not re.search(rf"(?i)\b{CHANGING}\b", part)):
            return True
    return False


@lru_cache(4096)
def value_order(text: str) -> bool:
    text = GET_BACK.sub("", text)
    for pattern in VALUE_ORDER:
        for found in pattern.finditer(text):
            if NEGATED.search(text[:found.start()]):
                continue
            # The thing ordered has to stand near the order, not only somewhere in the message.
            near = " ".join(text[found.end():].split()[:14])
            if VALUE.search(near) or re.search(rf"(?i)\b{THINGS}\b", near) or VALUE.search(found[0]):
                return True
            # A leading subject can sit immediately before the order: "For MG03, please request Cork."
            lead = text[max(0, found.start() - 100):found.start()].rstrip(" \t,:;-")
            # Or stand as the subject of it: "MG03 Cork must be introduced."
            named = re.match(r"(?i)(?:should|must|needs?|ha(?:s|ve))\b", found[0])
            if any(subject.end() == len(lead) or ((named or re.search(r"[>\u203a\u00bb\u2192]", subject[0]))
                                                  and PATH_END.fullmatch(lead, subject.end() - 1))
                   for subject in VALUE.finditer(lead)):
                return True
    return False


def value_orders(text: str) -> list[str]:
    """The sentences of a message that order a change to a merchandise value."""
    text = re.sub(r"\.{2,}|\u2026", ",", LINK.sub(" ", text.replace("\u2019", "'").replace("\u2018", "'")))
    if not VALUE.search(text):
        return []
    parts = [words for words, _ in pieces(text)]
    near = {place for index, words in enumerate(parts) if VALUE.search(words) for place in range(index - LIST, index + LIST + 1)}
    return [part for index, part in enumerate(parts) if index in near and value_order(part)]


def value_request(text: str) -> bool:
    """Does a message order a change to a merchandise value, with or without a division's name?

    Only the check before a send uses this. A reply on the user's own screen may name such work freely.
    """
    return bool(value_orders(text))
