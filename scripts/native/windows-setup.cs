using System;
using System.Drawing;
using System.Windows.Forms;

namespace LittleHeroesVillage.Setup
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if (args.Length == 1 && args[0] == "--self-test")
                return SelfTest();
            if (args.Length != 0) return 2;
            using (var form = new SetupForm()) Application.Run(form);
            return 0;
        }

        private static int SelfTest()
        {
            using (var form = new SetupForm())
            {
                if (form.CurrentPage != 0 || form.BackButton.Enabled ||
                    form.NextButton.Enabled || form.AcceptBox.Checked) return 10;
                form.AcceptBox.Checked = true;
                if (!form.NextButton.Enabled) return 11;
                form.Advance();
                if (form.CurrentPage != 1 || !form.BackButton.Enabled ||
                    form.NextButton.Enabled) return 12;
                form.GoBack();
                if (form.CurrentPage != 0 || !form.NextButton.Enabled) return 13;
                form.AcceptBox.Checked = false;
                if (form.NextButton.Enabled) return 14;
                return 0;
            }
        }
    }

    internal sealed class SetupForm : Form
    {
        internal int CurrentPage { get; private set; }
        internal readonly CheckBox AcceptBox;
        internal readonly Button BackButton;
        internal readonly Button NextButton;
        private readonly Label heading;
        private readonly Label body;

        internal SetupForm()
        {
            Text = "Little Heroes Village Setup - development preview";
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(680, 440);
            MinimumSize = new Size(640, 420);
            AutoScaleMode = AutoScaleMode.Font;
            Font = new Font("Segoe UI", 10);
            var layout = new TableLayoutPanel { Dock = DockStyle.Fill,
                Padding = new Padding(24), ColumnCount = 1, RowCount = 5 };
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            heading = new Label { AutoSize = true, Font = new Font(Font.FontFamily, 20, FontStyle.Bold),
                ForeColor = Color.FromArgb(32, 74, 91), Margin = new Padding(0, 0, 0, 18) };
            body = new Label { Dock = DockStyle.Fill, AutoSize = false };
            AcceptBox = new CheckBox { AutoSize = true, Text = "I understand this unsigned development preview does not install anything." };
            AcceptBox.CheckedChanged += delegate { RenderPage(); };
            var notice = new Label { AutoSize = true, Text = "Development preview - installation is not enabled." };
            var buttons = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, FlowDirection = FlowDirection.RightToLeft };
            var cancel = new Button { Text = "Close", AutoSize = true, DialogResult = DialogResult.Cancel };
            NextButton = new Button { Text = "Next", AutoSize = true };
            BackButton = new Button { Text = "Back", AutoSize = true };
            NextButton.Click += delegate { Advance(); };
            BackButton.Click += delegate { GoBack(); };
            buttons.Controls.Add(cancel);
            buttons.Controls.Add(NextButton);
            buttons.Controls.Add(BackButton);
            layout.Controls.Add(heading, 0, 0);
            layout.Controls.Add(body, 0, 1);
            layout.Controls.Add(AcceptBox, 0, 2);
            layout.Controls.Add(notice, 0, 3);
            layout.Controls.Add(buttons, 0, 4);
            Controls.Add(layout);
            CancelButton = cancel;
            AcceptButton = NextButton;
            RenderPage();
        }

        internal void Advance()
        {
            if (CurrentPage == 0 && AcceptBox.Checked) { CurrentPage = 1; RenderPage(); }
        }

        internal void GoBack()
        {
            if (CurrentPage == 1) { CurrentPage = 0; RenderPage(); }
        }

        private void RenderPage()
        {
            heading.Text = CurrentPage == 0 ? "Welcome to Little Heroes Village" : "Installation overview";
            body.Text = CurrentPage == 0
                ? "A local home for family chores, rewards and little achievements.\r\n\r\nThis wizard is a development preview. No files, services, network settings or family data will be changed."
                : "Planned installation: Windows 11 x64, local application and private PostgreSQL database.\r\n\r\nThe next development stage will add prerequisite checks. Installation remains disabled until the secure backend is connected and tested.";
            AcceptBox.Visible = CurrentPage == 0;
            BackButton.Enabled = CurrentPage == 1;
            NextButton.Enabled = CurrentPage == 0 && AcceptBox.Checked;
            NextButton.Text = CurrentPage == 0 ? "Next" : "Install (unavailable)";
        }
    }
}
