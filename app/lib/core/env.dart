/// Values come from `--dart-define-from-file=env.json` locally, or from the
/// SUPABASE_URL / SUPABASE_ANON_KEY repository secrets in GitHub Actions.
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get configured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
