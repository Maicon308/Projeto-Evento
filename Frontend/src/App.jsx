import { BrowserRouter, Routes, Route } from 'react-router-dom';
import Recepcao from './pages/Recepcao';
import Admin from './pages/Admin';

function App() {
  return (
    <BrowserRouter>
      <Routes>
        <Route path="/" element={<Recepcao />} />
        <Route path="/admin" element={<Admin />} />
      </Routes>
    </BrowserRouter>
  );
}

export default App;