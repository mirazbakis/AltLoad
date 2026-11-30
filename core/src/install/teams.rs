// Developer teams: list them with their membership, and pick the one the user chose.

use super::*;

use isideload::dev::device_type::dev_url;

/// A team with what kind of membership it has.
#[derive(Clone, Debug)]
pub(super) struct TeamInfo {
    pub(super) team: DeveloperTeam,
    /// "free", "individual", "organization" or "unknown".
    pub(super) kind: &'static str,
}

impl TeamInfo {
    pub(super) fn json(&self) -> serde_json::Value {
        serde_json::json!({
            "id": self.team.team_id,
            "name": self.team.name.clone().unwrap_or_default(),
            "type": self.team.r#type.clone().unwrap_or_default(),
            "kind": self.kind,
        })
    }
}

/// Personal teams on a free Apple ID are "Individual" with a single free
/// provisioning membership.
pub(super) fn team_kind(team_type: Option<&str>, memberships: &[String]) -> &'static str {
    match team_type {
        Some("Company/Organization") => "organization",
        Some("Individual") => {
            if memberships.len() == 1 && memberships[0].to_lowercase().contains("free") {
                "free"
            } else {
                "individual"
            }
        }
        _ => "unknown",
    }
}

fn team_from(dict: &plist::Dictionary) -> Option<TeamInfo> {
    let s = |k: &str| dict.get(k).and_then(|v| v.as_string()).map(str::to_string);
    let team_id = s("teamId")?;
    let memberships: Vec<String> = dict
        .get("memberships")
        .and_then(|v| v.as_array())
        .map(|a| {
            a.iter()
                .filter_map(|m| m.as_dictionary())
                .map(|m| m.get("name").and_then(|v| v.as_string()).unwrap_or_default().to_string())
                .collect()
        })
        .unwrap_or_default();
    let team_type = s("type");
    Some(TeamInfo {
        kind: team_kind(team_type.as_deref(), &memberships),
        team: DeveloperTeam { name: s("name"), team_id, r#type: team_type, status: s("status") },
    })
}

/// Every team on the Apple ID: paid ones first (their apps last a year and they have
/// far higher limits), otherwise in the order Apple lists them.
pub(super) async fn list_teams(dev: &mut DeveloperSession) -> Result<Vec<TeamInfo>, String> {
    let raw: Vec<plist::Dictionary> = dev
        .send_dev_request(&dev_url("listTeams", DeveloperDeviceType::Any), None, "teams")
        .await
        .map_err(|e| err("Couldn't load your developer teams", e))?;
    let mut teams: Vec<TeamInfo> = raw.iter().filter_map(team_from).collect();
    paid_first(&mut teams);
    if teams.is_empty() {
        return Err("This Apple ID has no developer team.".into());
    }
    Ok(teams)
}

fn paid_first(teams: &mut [TeamInfo]) {
    teams.sort_by_key(|t| t.kind == "free");
}

/// The team whose ID is `wanted`, else the first. The note says why the first
/// was used when a team was asked for and isn't there.
pub(super) fn pick_team(teams: &[TeamInfo], wanted: Option<&str>) -> Option<(TeamInfo, Option<String>)> {
    let first = teams.first()?.clone();
    let wanted = wanted.map(str::trim).filter(|w| !w.is_empty());
    let Some(wanted) = wanted else { return Some((first, None)) };
    match teams.iter().find(|t| t.team.team_id.eq_ignore_ascii_case(wanted)) {
        Some(team) => Some((team.clone(), None)),
        None => {
            let name = first.team.name.clone().unwrap_or_default();
            Some((
                first.clone(),
                Some(format!(
                    "Team {wanted} isn't on this Apple ID anymore, so {} ({}) was used.",
                    if name.is_empty() { "the first team" } else { name.as_str() },
                    first.team.team_id
                )),
            ))
        }
    }
}

/// Lists the teams and picks one, reporting which.
pub(super) async fn choose_team(
    dev: &mut DeveloperSession,
    wanted: Option<&str>,
    cbs: Callbacks,
) -> Result<(TeamInfo, Vec<TeamInfo>, Option<String>), String> {
    let teams = list_teams(dev).await?;
    use_team(teams, wanted, cbs)
}

fn use_team(
    teams: Vec<TeamInfo>,
    wanted: Option<&str>,
    cbs: Callbacks,
) -> Result<(TeamInfo, Vec<TeamInfo>, Option<String>), String> {
    let (team, note) = pick_team(&teams, wanted).ok_or("This Apple ID has no developer team.")?;
    let name = team.team.name.clone().unwrap_or_default();
    cbs.progress(&format!("Using team {} ({})", if name.is_empty() { "-" } else { &name }, team.team.team_id), -1.0);
    if let Some(note) = &note {
        cbs.progress(note, -1.0);
    }
    Ok((team, teams, note))
}

/// Like `choose_team`, but asks when there are several, within the sign-in that is
/// already open.
pub(super) async fn ask_for_team(
    dev: &mut DeveloperSession,
    cbs: Callbacks,
    replies: Replies,
) -> Result<(TeamInfo, Vec<TeamInfo>, Option<String>), String> {
    let teams = list_teams(dev).await?;
    if teams.len() < 2 {
        return use_team(teams, None, cbs);
    }
    let json = serde_json::json!({ "teams": teams.iter().map(TeamInfo::json).collect::<Vec<_>>() });
    cbs.prompt(PROMPT_TEAM, &json.to_string());
    let reply = replies.lock().await.recv().await.unwrap_or_else(|| "abort".to_string());
    if reply.trim() == "abort" {
        return Err("Cancelled.".into());
    }
    use_team(teams, Some(&reply), cbs)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn team(id: &str, kind: &'static str) -> TeamInfo {
        TeamInfo {
            team: DeveloperTeam { name: Some(format!("Team {id}")), team_id: id.into(), r#type: None, status: None },
            kind,
        }
    }

    #[test]
    fn kinds_follow_type_and_membership() {
        assert_eq!(team_kind(Some("Individual"), &["Xcode Free Provisioning Program".into()]), "free");
        assert_eq!(team_kind(Some("Individual"), &["Apple Developer Program".into()]), "individual");
        assert_eq!(team_kind(Some("Individual"), &[]), "individual");
        assert_eq!(team_kind(Some("Company/Organization"), &[]), "organization");
        assert_eq!(team_kind(None, &[]), "unknown");
    }

    #[test]
    fn picks_the_wanted_team_or_the_first() {
        let teams = vec![team("AAA", "free"), team("BBB", "organization")];
        let (t, note) = pick_team(&teams, Some("BBB")).unwrap();
        assert_eq!(t.team.team_id, "BBB");
        assert!(note.is_none());

        let (t, note) = pick_team(&teams, Some("bbb")).unwrap();
        assert_eq!(t.team.team_id, "BBB");
        assert!(note.is_none());

        let (t, note) = pick_team(&teams, None).unwrap();
        assert_eq!(t.team.team_id, "AAA");
        assert!(note.is_none());

        let (t, note) = pick_team(&teams, Some("  ")).unwrap();
        assert_eq!(t.team.team_id, "AAA");
        assert!(note.is_none());

        let (t, note) = pick_team(&teams, Some("CCC")).unwrap();
        assert_eq!(t.team.team_id, "AAA");
        assert!(note.unwrap().contains("CCC"));

        assert!(pick_team(&[], Some("AAA")).is_none());
    }

    #[test]
    fn a_paid_team_comes_before_the_free_one() {
        let mut teams = vec![team("FREE", "free"), team("PAID", "individual"), team("ORG", "organization")];
        paid_first(&mut teams);
        let ids: Vec<_> = teams.iter().map(|t| t.team.team_id.as_str()).collect();
        assert_eq!(ids, ["PAID", "ORG", "FREE"]);
    }

    #[test]
    fn reads_a_listed_team() {
        let mut membership = plist::Dictionary::new();
        membership.insert("name".into(), plist::Value::String("Xcode Free Provisioning Program".into()));
        let mut dict = plist::Dictionary::new();
        dict.insert("teamId".into(), plist::Value::String("ABC123".into()));
        dict.insert("name".into(), plist::Value::String("Personal Team".into()));
        dict.insert("type".into(), plist::Value::String("Individual".into()));
        dict.insert("memberships".into(), plist::Value::Array(vec![plist::Value::Dictionary(membership)]));
        let info = team_from(&dict).unwrap();
        assert_eq!(info.team.team_id, "ABC123");
        assert_eq!(info.kind, "free");
        assert_eq!(info.json()["name"], "Personal Team");
        assert!(team_from(&plist::Dictionary::new()).is_none());
    }
}
