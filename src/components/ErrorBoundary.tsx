import { Component, type ErrorInfo, type ReactNode } from 'react';
import { reportError } from '../lib/errorReport';
import { PlatformMessage } from '../platform/PlatformHome';

/**
 * Last line of defense: a rendering bug shows a "reload" screen (instead of a blank page) and is reported.
 * After a deploy, a phone with the old page open can fail to download a lazy chunk — reloading fixes it.
 */
export class ErrorBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  componentDidCatch(error: Error, info: ErrorInfo) {
    const stale = /dynamically imported module|Importing a module script failed/i.test(error.message);
    if (stale) return;
    // The component path tells which screen broke; it goes after the JS stack.
    error.stack = `${error.stack ?? ''}\n--- componentes:${(info.componentStack ?? '').split('\n').slice(0, 6).join('\n')}`;
    reportError(error, 'render');
  }

  render() {
    if (!this.state.failed) return this.props.children;
    return (
      <PlatformMessage text="Algo deu errado ao abrir esta página.">
        <button className="platform-btn" onClick={() => window.location.reload()}>
          Recarregar
        </button>
      </PlatformMessage>
    );
  }
}
