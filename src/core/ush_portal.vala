namespace Singularity.Shell {

    [DBus (name = "dev.sinty.ush.Portal1")]
    public class UshPortalService : Object {
        private unowned SingularityApp _app;

        public UshPortalService(SingularityApp app) {
            _app = app;
        }

        public async string show_permission(string category, string resource, string reason) throws Error {
            return yield _app.show_permission(category, resource, reason);
        }

        public async bool show_confirm(string title, string body) throws Error {
            return yield _app.show_confirm(title, body);
        }

        public async bool show_choice(string title, string body, string allow_label, string block_label) throws Error {
            return yield _app.show_choice(title, body, allow_label, block_label);
        }
    }
}
