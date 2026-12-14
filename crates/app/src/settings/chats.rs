use gpui_kit::component::v_flex;
use gpui_kit::*;
use teams_core::{ChatSection, ChatSettingChange};

use super::account::{DENSITY, ENTER_KEY, account_select};
use super::rows::{caption, toggle_row};
use crate::app_state::AppState;
use crate::theme;

const MARKDOWN_DETAIL: &str = "Use mark-down language to define the structure and appearance of messages. Your formatting will take effect once you send your message. When this is on, the formatting options menu won't be visible.";
const ACTIONS_DETAIL: &str = "Reactions and More options appear when you right click a message instead of when you point at it.";
const RECEIPTS_DETAIL: &str = "Let people know when you've seen their messages and know when they've seen yours. Close and reopen any chat windows for the setting to take effect in those chats.";
const THREAD_COLLAPSE_DETAIL: &str = "Hide all replies on channel post cards behind the reply count link. By default the last 3 replies are shown inline.";
const OLDEST_FIRST_DETAIL: &str = "Show channel posts in chronological order (oldest activity first) instead of newest activity first.";
const COMBINED_VIEW_DETAIL: &str = "Show chats and teams channels together in the same sidebar panel instead of on separate tabs.";
const LINEAR_LAYOUT_DETAIL: &str = "Show all messages on the left side with avatars and names, like a channel feed. By default your own messages appear on the right.";

pub fn render(app: &Entity<AppState>, cx: &App) -> Div {
    let state = app.read(cx);
    let muted_section = state.directory.section_settings.enabled(ChatSection::Muted);
    let settings = state.account_chat_settings();
    let markdown_mode = state.markdown_mode;
    let actions_on_right_click = state.actions_on_right_click;
    let linear_layout = state.linear_layout;
    let channel_thread_collapse = state.channel_thread_collapse;
    let channel_oldest_first = state.channel_oldest_first;
    let combined_chats_channels = state.combined_chats_channels;
    let (section_app, markdown_app, receipts_app, actions_app, linear_app, collapse_app, oldest_app, combined_app) = (
        app.clone(),
        app.clone(),
        app.clone(),
        app.clone(),
        app.clone(),
        app.clone(),
        app.clone(),
        app.clone(),
    );
    v_flex()
        .w_full()
        .child(caption("CHAT LIST"))
        .child(
            toggle_row(
                "settings-muted-section",
                "Show muted items in their own section",
                "Read from your Teams account",
                theme::text_muted(),
                muted_section,
            )
            .on_click(move |_, _, cx| {
                section_app.update(cx, |state, cx| {
                    state.set_chat_section(ChatSection::Muted, !muted_section, cx)
                })
            }),
        )
        .child(caption("CHATS"))
        .child(account_select(
            app,
            (
                "settings-message-density",
                "Message density",
                "Compact your chats and see more messages",
            ),
            &DENSITY,
            settings.message_density,
            ChatSettingChange::MessageDensity,
        ))
        .child(account_select(
            app,
            (
                "settings-enter-key",
                "When writing a message, press Enter to",
                "This setting doesn't apply when message formatting is active.",
            ),
            &ENTER_KEY,
            settings.enter_key,
            ChatSettingChange::EnterKey,
        ))
        .child(
            toggle_row(
                "settings-markdown",
                "Format messages using mark-down",
                MARKDOWN_DETAIL,
                theme::text_muted(),
                markdown_mode,
            )
            .on_click(move |_, _, cx| {
                markdown_app.update(cx, |state, cx| state.set_markdown_mode(!markdown_mode, cx))
            }),
        )
        .child(
            toggle_row(
                "settings-actions-on-right-click",
                "Show message actions on right click",
                ACTIONS_DETAIL,
                theme::text_muted(),
                actions_on_right_click,
            )
            .on_click(move |_, _, cx| {
                actions_app.update(cx, |state, cx| {
                    state.set_actions_on_right_click(!actions_on_right_click, cx)
                })
            }),
        )
        .child(
            toggle_row(
                "settings-linear-layout",
                "Show all messages on the left",
                LINEAR_LAYOUT_DETAIL,
                theme::text_muted(),
                linear_layout,
            )
            .on_click(move |_, _, cx| {
                linear_app.update(cx, |state, cx| {
                    state.set_linear_layout(!linear_layout, cx)
                })
            }),
        )
        .child(
            toggle_row(
                "settings-read-receipts",
                "Read receipts",
                RECEIPTS_DETAIL,
                theme::text_muted(),
                settings.read_receipts,
            )
            .on_click(move |_, _, cx| {
                receipts_app.update(cx, |state, cx| {
                    state.save_chat_setting(
                        ChatSettingChange::ReadReceipts(!settings.read_receipts),
                        cx,
                    )
                })
            }),
        )
        .child(caption("CHANNELS"))
        .child(
            toggle_row(
                "settings-channel-thread-collapse",
                "Collapse all thread replies",
                THREAD_COLLAPSE_DETAIL,
                theme::text_muted(),
                channel_thread_collapse,
            )
            .on_click(move |_, _, cx| {
                collapse_app.update(cx, |state, cx| {
                    state.set_channel_thread_collapse(!channel_thread_collapse, cx)
                })
            }),
        )
        .child(
            toggle_row(
                "settings-channel-oldest-first",
                "Show posts oldest first",
                OLDEST_FIRST_DETAIL,
                theme::text_muted(),
                channel_oldest_first,
            )
            .on_click(move |_, _, cx| {
                oldest_app.update(cx, |state, cx| {
                    state.set_channel_oldest_first(!channel_oldest_first, cx)
                })
            }),
        )
        .child(caption("NAVIGATION"))
        .child(
            toggle_row(
                "settings-combined-chats-channels",
                "Show chats and channels together",
                COMBINED_VIEW_DETAIL,
                theme::text_muted(),
                combined_chats_channels,
            )
            .on_click(move |_, _, cx| {
                combined_app.update(cx, |state, cx| {
                    state.set_combined_chats_channels(!combined_chats_channels, cx)
                })
            }),
        )
}
