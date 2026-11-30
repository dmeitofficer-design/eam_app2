class GitHubProfile {
  final String username;
  final String displayName;
  final String avatarUrl;

  const GitHubProfile({
    required this.username,
    required this.displayName,
    required this.avatarUrl,
  });

  factory GitHubProfile.fromJson(Map<String, dynamic> json) {
    return GitHubProfile(
      username: json['login'] ?? '',
      displayName: json['name'] ?? json['login'] ?? '',
      avatarUrl: json['avatar_url'] ?? '',
    );
  }
}
/// The app's developer, shown in the drawer and the account sheet. Fixed
/// rather than fetched: GitHub's unauthenticated API allows 60 calls an
/// hour per network, which an office of phones on one connection exhausts.
const developerProfile = GitHubProfile(
  username: 'firefish46',
  displayName: 'Md. Mehedi Hasan',
  // github.com/<user>.png redirects to the avatar without the API.
  avatarUrl: 'https://github.com/firefish46.png',
);
