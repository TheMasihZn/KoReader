-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for Q rules (qrules.lua): policy.tsv channels, NFC tags.tsv, the NFC mailbox record.
Run by tools/corridor/test.lua:  dofile("tools/corridor/qrules_test.lua")(check)
]]
return function(check)
    local R = dofile("plugins/q.koplugin/qrules.lua")

    -- globs
    check(R.globMatch("*.apk", "builds/x/app.apk"), "*.apk matches in any folder")
    check(not R.globMatch("*.apk", "builds/x/app.apks"), "*.apk is not *.apks")
    check(R.globMatch("builds/**", "builds/a/b/c.bin") and R.globMatch("builds/**", "builds/c.bin"), "builds/** at any depth")
    check(not R.globMatch("builds/**", "books/builds.txt"), "builds/** not elsewhere")
    check(R.globMatch("**/build/outputs/**", "code/app/build/outputs/apk/x.apk"), "**/build/outputs/** deep")
    check(R.globMatch("**/build/outputs/**", "build/outputs/x"), "**/ also matches at the root")
    check(R.globMatch("**", "anything/at/all.txt"), "** matches all")
    check(R.globMatch("docs/?.md", "docs/a.md") and not R.globMatch("docs/?.md", "docs/ab.md"), "? is one char")

    -- default policy
    local p = R.parsePolicy(R.DEFAULT_POLICY)
    check(#p == 6, "default policy has 6 rules: " .. #p)
    check(R.channelsFor(p, "builds/masih-all-in-one.apk") == "local", "builds are local only")
    check(R.channelsFor(p, "ai/models/qwen.gguf") == "local", "models are local only")
    check(R.channelsFor(p, "books/a.epub") == "all", "books go everywhere")
    check(not R.toDrive(p, "x/y.apk") and R.toDrive(p, "notes.md"), "toDrive follows the policy")
    check(R.channelsFor(R.parsePolicy("# only comments\nbad line\n"), "a") == "all", "no rules: all")
    local ex = R.driveExcludes(p)
    check(ex:find("\nbuilds/%*%*\n") and ex:find("\n%*%.apk\n") and not ex:find("\n%*%*\n"), "rclone excludes: local-only globs, no catch-all")

    -- NFC tags
    local tags = R.parseTags(table.concat({
        "# comment",
        "04:a1:b2:c3:d4:e5:f6\tdesk\tsync\t",
        "04A1B2C3D4E5F6\tdesk-pc\topen\tbuilds/\tpc",
        "04A1B2C3D4E5F7\tkeys\tpubkey\tssh/masih.pub",
        "zz\tbroken\tsync",
        "04A1B2C3D4E5F8\tno action\t\t",
    }, "\n"))
    check(#tags == 3, "three good tag lines: " .. #tags)
    check(R.normalizeUid("04:a1 b2") == "04A1B2", "UID normalized")
    local t = R.tagAction(tags, "04 A1 B2 C3 D4 E5 F6", "phone")
    check(t and t.action == "sync" and t.name == "desk", "same tag on the phone: sync")
    t = R.tagAction(tags, "04a1b2c3d4e5f6", "pc")
    check(t and t.action == "open" and t.param == "builds/", "same tag on the PC: its own line wins")
    check(R.tagAction(tags, "0000000000", "pc") == nil, "unknown tag: nil")
    check(#R.parseTags(R.DEFAULT_TAGS) == 0, "default tags file is only comments and examples")

    -- mailbox
    local rec = R.mailboxText("phone|1", 42, "a1b2c3d4e5f60708", 1766240000)
    check(rec == "Q1|phone_1|42|a1b2c3d4|1766240000", "mailbox record: " .. rec)
    check(#rec <= 144, "fits an NTAG213")
    local m = R.parseMailbox(rec)
    check(m and m.node == "phone_1" and m.seq == 42 and m.state == "a1b2c3d4", "mailbox parsed back")
    check(R.parseMailbox("hello") == nil, "not a mailbox record")
    check(R.mailboxVerdict(m, "a1b2c3d4ffff", 40) == "same", "same state: all one")
    check(R.mailboxVerdict(m, "00000000", 40) == "behind", "older here: take from the writer")
    check(R.mailboxVerdict(m, "00000000", 50) == "ahead", "newer here: write the tag")
    check(R.mailboxVerdict(nil, "00", 1) == "ahead", "empty tag: write it")
end
