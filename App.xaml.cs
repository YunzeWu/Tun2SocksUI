using Microsoft.UI.Xaml;

namespace Tun2SocksUI;

public partial class App : Application
{
    private const string MutexName = @"Local\Tun2SocksUI_SingleInstance_Mutex";
    private const string ActivateEventName = @"Local\Tun2SocksUI_Activate_Event";

    private static Mutex? _singleInstanceMutex;
    private static EventWaitHandle? _activateEvent;
    private static CancellationTokenSource? _listenCts;
    private MainWindow? _window;

    public App()
    {
        _singleInstanceMutex = new Mutex(initiallyOwned: true, MutexName, out bool isFirstInstance);
        if (!isFirstInstance)
        {
            // 通知已在后台（或托盘）运行的实例恢复显示主窗口，然后直接退出
            try
            {
                using var existingEvent = EventWaitHandle.OpenExisting(ActivateEventName);
                existingEvent.Set();
            }
            catch
            {
            }

            Environment.Exit(0);
            return;
        }

        _activateEvent = new EventWaitHandle(false, EventResetMode.AutoReset, ActivateEventName);
        InitializeComponent();
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        _window = new MainWindow();
        _window.Activate();

        if (_activateEvent is not null)
        {
            _listenCts = new CancellationTokenSource();
            var token = _listenCts.Token;
            var evt = _activateEvent;
            var dispatcher = _window.DispatcherQueue;

            _ = Task.Run(() =>
            {
                var handles = new WaitHandle[] { evt, token.WaitHandle };
                while (!token.IsCancellationRequested)
                {
                    int signaled = WaitHandle.WaitAny(handles);
                    if (signaled == 0 && _window is not null)
                    {
                        dispatcher.TryEnqueue(() => _window.ShowFromTray());
                    }
                    else
                    {
                        break;
                    }
                }
            }, token);
        }
    }

    public static void CleanupSingleInstance()
    {
        try { _listenCts?.Cancel(); } catch { }
        try { _activateEvent?.Dispose(); } catch { }
        try
        {
            _singleInstanceMutex?.ReleaseMutex();
            _singleInstanceMutex?.Dispose();
        }
        catch
        {
        }
    }
}
