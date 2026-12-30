local _ = require("gettext")
return {
    fullname = _("Animator"),
    description = _([[Write a text and it burns: a small tensor computes the fire, the fire is laid over the text as a mask, frame by frame, and only the changes between the frames are kept. The boot animation of UniOS is made with it.]]),
    app = { icon = "appbar.typeset", order = 32 },
}
