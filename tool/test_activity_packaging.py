import sqlite3
import unittest
from pathlib import Path
from download_media import media_paths

class ActivityPackagingTest(unittest.TestCase):
    def test_activity_backgrounds_pieces_and_question_images_are_collected(self):
        db = sqlite3.connect(':memory:')
        db.executescript(Path(__file__).with_name('offline_schema.sql').read_text())
        db.execute("INSERT INTO texts(text_id,user_id,main_image,images,practical_activity_tip) VALUES(1,0,?,?,?)", (
            'practicalactivities/board.png', 'practicalactivities/pieces.txt', '<img src="/uploads/tip.png">'))
        db.execute("INSERT INTO questions(question_id,assessment_id,question_text,question_type,main_image,images,options,hint) VALUES(1,1,'Place pieces','draganddrop',?,?,?,?)", (
            '/uploads/questions/board.png', '["aW1hZ2U="]', '["<img src=\\"/storage/uploads/option.png\\">"]', '<img src="/uploads/hint.png">'))
        paths = media_paths(db, True)
        self.assertIn('uploads/practicalactivities/board.png', paths)
        self.assertIn('uploads/practicalactivities/pieces.txt', paths)
        self.assertIn('uploads/questions/board.png', paths)
        self.assertIn('uploads/tip.png', paths)
        self.assertIn('uploads/option.png', paths)
        self.assertIn('uploads/hint.png', paths)
        self.assertEqual(len(paths), 6)
        db.close()

if __name__ == '__main__':
    unittest.main()
