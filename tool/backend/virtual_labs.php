<?php

/*
| Virtual labs, by subject. Used by the website's lab viewer and by the
| offline content package, so both always offer the same labs.
|
| Each `htmlFile` is a page in public/public_html.
*/

return [
    'labs' => [
        'physics' => [
            'forces-motion' => ['title' => 'Forces and Motion', 'description' => 'Explore Newton\'s laws of motion through interactive simulations.', 'htmlFile' => 'forces-and-motion-basics_en.html'],
            'projectile-motion' => ['title' => 'Projectile Motion', 'description' => 'Study the parabolic motion of objects under gravity.', 'htmlFile' => 'projectile-motion_en.html'],
            'pendulum' => ['title' => 'Pendulum Lab', 'description' => 'Investigate the factors affecting pendulum motion.', 'htmlFile' => 'pendulum-lab_en.html'],
            'masses-springs' => ['title' => 'Masses and Springs', 'description' => 'Explore Hooke\'s Law with virtual springs and weights.', 'htmlFile' => 'masses-and-springs_en.html'],
            'energy-skate-park' => ['title' => 'Energy Skate Park', 'description' => 'Learn about energy conservation as a skater moves along different tracks.', 'htmlFile' => 'energy-skate-park_en.html'],
            'centripetal-force' => ['title' => 'Centripetal Force', 'description' => 'Understand the forces in circular motion.', 'htmlFile' => 'centriputalForceBall.html'],
            'car-banked-turn' => ['title' => 'Car Motion on Banked Turn', 'description' => 'Study how banked turns affect vehicle motion.', 'htmlFile' => 'carMotionOnBankedTurn.html'],
            'wave-string' => ['title' => 'Wave on a String', 'description' => 'Visualize and manipulate transverse waves on a string.', 'htmlFile' => 'wave-on-a-string_en.html'],
            'wave-interference' => ['title' => 'Wave Interference', 'description' => 'Observe how waves interact and create interference patterns.', 'htmlFile' => 'wave-interference_en.html'],
            'waves-intro' => ['title' => 'Waves Intro', 'description' => 'Introduction to wave properties and behaviors.', 'htmlFile' => 'waves-intro_en.html'],
            'sound-waves' => ['title' => 'Sound Waves', 'description' => 'Explore the properties of sound waves and how they travel.', 'htmlFile' => 'sound-waves_en.html'],
            'fourier-waves' => ['title' => 'Fourier: Making Waves', 'description' => 'Understand how complex waves can be broken down into simpler components.', 'htmlFile' => 'fourier-making-waves_en.html'],
            'bending-light' => ['title' => 'Bending Light', 'description' => 'Investigate refraction and reflection of light.', 'htmlFile' => 'bending-light_en.html'],
            'geometric-optics' => ['title' => 'Geometric Optics', 'description' => 'Study how light rays behave with lenses and mirrors.', 'htmlFile' => 'geometric-optics_en.html'],
            'geometric-optics-basics' => ['title' => 'Geometric Optics Basics', 'description' => 'Learn the fundamental principles of geometric optics.', 'htmlFile' => 'geometric-optics-basics_en.html'],
            'circuit-construction' => ['title' => 'Circuit Construction Kit', 'description' => 'Build and test electric circuits to understand electrical principles.', 'htmlFile' => 'circuit-construction-kit-ac-virtual-lab_en.html'],
            'energy-forms' => ['title' => 'Energy Forms and Changes', 'description' => 'Explore different forms of energy and how they transform.', 'htmlFile' => 'energy-forms-and-changes_en.html'],
            'electromagnetic' => ['title' => 'Electromagnetic Lab', 'description' => 'Study electromagnetic phenomena and their applications.', 'htmlFile' => 'electomagnetic.html'],
            'thermal-expansion' => ['title' => 'Thermal Expansion', 'description' => 'Investigate how materials expand when heated.', 'htmlFile' => 'thermal-expansion.html'],
            'build-atom' => ['title' => 'Build an Atom', 'description' => 'Create atoms by adding protons, neutrons, and electrons.', 'htmlFile' => 'build-an-atom_en.html'],
            'isotopes' => ['title' => 'Isotopes and Atomic Mass', 'description' => 'Learn about isotopes and how they affect atomic mass.', 'htmlFile' => 'isotopes-and-atomic-mass_en.html'],
        ],
        'chemistry' => [
            'build-atom' => ['title' => 'Build an Atom', 'description' => 'Create atoms by adding protons, neutrons, and electrons to understand atomic structure.', 'htmlFile' => 'build-an-atom_en.html'],
            'molecule-shapes' => ['title' => 'Molecule Shapes', 'description' => 'Explore how electron pairs affect molecular geometry and bond angles.', 'htmlFile' => 'molecule-shapes_en.html'],
            'molecule-shapes-basics' => ['title' => 'Molecule Shapes Basics', 'description' => 'Learn the fundamental principles of molecular geometry.', 'htmlFile' => 'molecule-shapes-basics_en.html'],
            'molecule-polarity' => ['title' => 'Molecule Polarity', 'description' => 'Investigate how bond polarity affects molecular polarity.', 'htmlFile' => 'molecule-polarity_en.html'],
            'build-molecule' => ['title' => 'Build a Molecule', 'description' => 'Construct molecules from atoms and explore molecular formulas.', 'htmlFile' => 'build-a-molecule_en.html'],
            'balancing-equations' => ['title' => 'Balancing Chemical Equations', 'description' => 'Practice balancing chemical equations with this interactive simulator.', 'htmlFile' => 'balancing-chemical-equations_en.html'],
            'reaction-rates' => ['title' => 'Rates of Reaction', 'description' => 'Explore factors that affect the rate of chemical reactions.', 'htmlFile' => 'rates-of-reaction.html'],
            'acid-base' => ['title' => 'Acid-Base Solutions', 'description' => 'Investigate acid-base equilibrium and pH in aqueous solutions.', 'htmlFile' => 'acid-base-solutions_en.html'],
            'ph-scale' => ['title' => 'pH Scale', 'description' => 'Explore the pH scale and test various solutions to understand acidity and alkalinity.', 'htmlFile' => 'ph-scale_en.html'],
        ],
        'biology' => [
            'cell-biology' => ['title' => 'Cell Structure and Function', 'description' => 'Explore the structure and function of animal and plant cells.', 'htmlFile' => 'cell-biology.html'],
            'gene-expression' => ['title' => 'Gene Expression', 'description' => 'Understand how genes are expressed and how this process is regulated.', 'htmlFile' => 'gene-expression_en.html'],
            'photosynthesis' => ['title' => 'Photosynthesis Lab', 'description' => 'Investigate the factors affecting the rate of photosynthesis.', 'htmlFile' => 'Rate of Photosynthesis Lab.html'],
            'photosynthesis-light' => ['title' => 'Light and Photosynthesis', 'description' => 'Study how different light conditions affect the photosynthetic process.', 'htmlFile' => 'photosynthesis-different-light.html'],
            'heart-rate' => ['title' => 'Heart Rate Lab', 'description' => 'Measure and analyze factors affecting human heart rate.', 'htmlFile' => 'heartRate.html'],
            'breathing-rate' => ['title' => 'Breathing Rate Lab', 'description' => 'Investigate factors that influence human respiratory rate.', 'htmlFile' => 'breathingRate.html'],
            'animal-physiology' => ['title' => 'Animal Physiology', 'description' => 'Explore various physiological systems in animals.', 'htmlFile' => 'animal-physiology.html'],
            'ecology' => ['title' => 'Ecology Simulator', 'description' => 'Investigate interactions between organisms and their environment.', 'htmlFile' => 'ecology_en.html'],
        ],
        'math' => [
            'graph-paper' => ['title' => 'Graph Paper', 'description' => 'Interactive graph paper for plotting points and drawing lines.', 'htmlFile' => 'graphPaperType2.html'],
            'graphing-quadratics' => ['title' => 'Graphing Quadratics', 'description' => 'Explore quadratic functions and how their graphs change with different parameters.', 'htmlFile' => 'graphing-quadratics_en.html'],
            'graphingLines' => ['title' => 'Graphing Lines', 'description' => 'Investigate linear functions and their representations.', 'htmlFile' => 'graphing-lines_en.html'],
            'graphsOfInequalities' => ['title' => 'Graphs of Inequalities', 'description' => 'Visualize solutions to systems of inequalities.', 'htmlFile' => 'graphs-of-Inequalities.html'],
            'rotation' => ['title' => 'Rotation', 'description' => 'Explore rotational transformations of objects in the coordinate plane.', 'htmlFile' => 'rotation.html'],
            'translation' => ['title' => 'Translation', 'description' => 'Study how objects move in the coordinate plane through translations.', 'htmlFile' => 'translation_.html'],
            'solid-shapes' => ['title' => 'Solid Shapes', 'description' => 'Explore 3D geometric shapes and their properties.', 'htmlFile' => '3d.html'],
            'number-line' => ['title' => 'Number Line', 'description' => 'Visualize numbers and operations on a number line.', 'htmlFile' => 'numberline.html'],
            'trigonometry' => ['title' => 'Trigonometry', 'description' => 'Interactive tools for understanding trigonometric concepts.', 'htmlFile' => 'trig-tour_en.html'],
            'bearings' => ['title' => 'Bearings', 'description' => 'Learn about directional bearings and their applications.', 'htmlFile' => 'bearings.html'],
        ]
    ],

    // Where the lab pages are, and the copies of the libraries they load from
    // the internet (made by the offline app's tool/build_labs.py).
    'source' => env('VIRTUAL_LABS_SOURCE', public_path('public_html')),
    'vendor' => env('VIRTUAL_LABS_VENDOR', resource_path('offline-labs/vendor')),

    // How each subject key is named for learners.
    'subject_names' => [
        'physics' => 'Physics',
        'chemistry' => 'Chemistry',
        'biology' => 'Biology',
        'math' => 'Mathematics',
    ],
];
