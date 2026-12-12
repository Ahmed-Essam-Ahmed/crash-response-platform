import { lazy, Suspense } from 'react';
import { AuthProvider, useAuth } from './auth';
import { ThemeProvider } from './theme';
import { AuroraBackground } from './components/AuroraBackground';
import { AuthScreen } from './components/AuthScreen';
import { AuthorityDashboard } from './components/authority/AuthorityDashboard';
import { ErrorBoundary } from './components/ErrorBoundary';
import { ControlRoom } from './components/control/ControlRoom';
import { ControlBar } from './components/control/ControlBar';

const Console = lazy(() => import('./components/Console').then((module) => ({ default: module.Console })));

function Gate() {
  const { session, ready } = useAuth();

  if (!ready) {
    return (
      <div className="grid min-h-dvh place-items-center">
        <AuroraBackground />
        <span className="text-sm text-muted">Loading your console…</span>
      </div>
    );
  }

  if (!session) return <AuthScreen />;
  if (session.user.role === 'demo_control') return <ControlRoom />;
  if (session.user.role === 'authority') return <AuthorityDashboard />;
  return (
    <>
      <Suspense fallback={<div className="grid min-h-dvh place-items-center"><AuroraBackground /><span className="text-sm text-muted">Opening your console…</span></div>}>
        <Console key={session.hospital?.hospital_id ?? 'console'} />
      </Suspense>
      <ControlBar />
    </>
  );
}

export default function App() {
  return (
    <ThemeProvider>
      <AuthProvider>
        <ErrorBoundary>
          <Gate />
        </ErrorBoundary>
      </AuthProvider>
    </ThemeProvider>
  );
}
