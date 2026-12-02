//! Iconos propios, dibujados a mano en SVG (trazo sobre rejilla de 24).

use rune::Icon;

macro_rules! icon {
    ($name:ident, $body:literal) => {
        pub static $name: Icon = Icon {
            name: concat!("pp-", stringify!($name)),
            view: 24.0,
            body: concat!(
                r#"<g fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">"#,
                $body,
                "</g>"
            ),
        };
    };
}

icon!(HOME, r#"<path d="M4 11.2 12 4l8 7.2"/><path d="M6 10v9.5h4.2v-5.2h3.6v5.2H18V10"/>"#);
icon!(
    SETTINGS,
    r#"<path d="M4 7h9.5"/><path d="M18 7h2"/><circle cx="15.7" cy="7" r="2.2"/><path d="M4 17h2.5"/><path d="M11 17h9"/><circle cx="8.7" cy="17" r="2.2"/>"#
);
icon!(SEARCH, r#"<circle cx="10.8" cy="10.8" r="6.3"/><path d="m15.6 15.6 4.4 4.4"/>"#);
icon!(
    FOLDER,
    r#"<path d="M3.5 7.2c0-1 .8-1.7 1.7-1.7h4l2.1 2.3h7.5c1 0 1.7.8 1.7 1.7v7.8c0 1-.8 1.7-1.7 1.7H5.2c-1 0-1.7-.8-1.7-1.7z"/>"#
);
icon!(PLAY, r#"<path d="M8 5.6v12.8c0 .8.9 1.3 1.6.8l9.6-6.4c.6-.4.6-1.2 0-1.6L9.6 4.8c-.7-.5-1.6 0-1.6.8z"/>"#);
icon!(DOWNLOAD, r#"<path d="M12 4v11"/><path d="m7.2 10.8 4.8 4.8 4.8-4.8"/><path d="M5 20h14"/>"#);
icon!(CHECK, r#"<path d="m4.8 12.6 4.6 4.6L19.4 7"/>"#);
icon!(
    ALERT,
    r#"<path d="M10.4 4.7 2.9 17.8c-.7 1.2.2 2.7 1.6 2.7h15c1.4 0 2.3-1.5 1.6-2.7L13.6 4.7c-.7-1.2-2.5-1.2-3.2 0z"/><path d="M12 9.5v4.2"/><circle cx="12" cy="17" r=".7"/>"#
);
icon!(
    COPY,
    r#"<rect x="8.5" y="8.5" width="11" height="11" rx="2.2"/><path d="M15.5 5.6V5.5a1.9 1.9 0 0 0-1.9-1.9H6.4a1.9 1.9 0 0 0-1.9 1.9v7.2a1.9 1.9 0 0 0 1.9 1.9h.1"/>"#
);
icon!(REFRESH, r#"<path d="M19.5 12a7.5 7.5 0 1 1-2.3-5.4"/><path d="M18.5 3.5v3.8h-3.8"/>"#);
icon!(
    TRASH,
    r#"<path d="M4.5 7h15"/><path d="M9.5 7V4.8h5V7"/><path d="m6.5 7 .8 12.3h9.4L17.5 7"/><path d="M10 11v4.5M14 11v4.5"/>"#
);
icon!(PLUS, r#"<path d="M12 5v14M5 12h14"/>"#);
icon!(BACK, r#"<path d="M19 12H5"/><path d="m11 6-6 6 6 6"/>"#);
icon!(
    LINK,
    r#"<path d="M10 14a4 4 0 0 0 5.8.2l3-3a4 4 0 0 0-5.7-5.7l-1.2 1.2"/><path d="M14 10a4 4 0 0 0-5.8-.2l-3 3a4 4 0 0 0 5.7 5.7l1.2-1.2"/>"#
);
icon!(
    EXTERNAL,
    r#"<path d="M13.5 4.5H19.5V10.5"/><path d="M19 5 11 13"/><path d="M17 14v4.2c0 .7-.6 1.3-1.3 1.3H5.8c-.7 0-1.3-.6-1.3-1.3V8.3C4.500 7.6 5.1 7 5.8 7H10"/>"#
);
icon!(MINUS, r#"<path d="M6 12h12"/>"#);
