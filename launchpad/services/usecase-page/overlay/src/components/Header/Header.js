// Launchpad overlay for carbon-ui/src/components/Header/Header.js (copied over the original at image build time).
// A deployed use-case service holds ONE page, so the cross-page menu is dropped (its links would lead nowhere useful).
import { Header, HeaderName } from '@carbon/react';
import Link from 'next/link';

const TutorialHeader = () => (
  <Header aria-label="IBM Power AI demo">
    <Link href="/" passHref legacyBehavior>
      <HeaderName prefix="IBM">EMEA AI on IBM Power Squad Demos</HeaderName>
    </Link>
  </Header>
);

export default TutorialHeader;
